class Bottle < ApplicationRecord
  belongs_to :catalog_checked_by, class_name: "User", optional: true
  scope :unchecked, -> { where(catalog_checked_at: nil) }

  belongs_to :created_by, class_name: "User", optional: true
  # Decks that call for this bottle (only published decks are ever shown).
  has_many :presentation_bottles, dependent: :destroy
  has_many :presentations, through: :presentation_bottles
  has_many :reviews, dependent: :destroy
  has_many :bottle_photos, dependent: :destroy
  has_many :bottle_edits, dependent: :destroy
  # Other names this bottle is known by (see BottleAlias). Matching only.
  has_many :aliases, class_name: "BottleAlias", dependent: :destroy
  # Slugs of bottles merged into this one; their old URLs redirect here.
  has_many :slug_redirects, class_name: "BottleSlugRedirect", dependent: :destroy

  # :thumb is the square crop for list rows. :portrait is for identity bands —
  # a bottle is tall, and a square crop of a phone snapshot spends most of the
  # frame on whatever was behind it rather than the bottle.
  has_one_attached :pinned_label_image do |attachable|
    attachable.variant :thumb, resize_to_fill: [ 400, 400 ], saver: { quality: 80 }
    attachable.variant :portrait, resize_to_fill: [ 320, 400 ], saver: { quality: 80 }
  end
  has_one_attached :label_image do |attachable|
    attachable.variant :thumb, resize_to_fill: [ 400, 400 ], saver: { quality: 80 }
    attachable.variant :portrait, resize_to_fill: [ 320, 400 ], saver: { quality: 80 }
  end

  validates :name, presence: true, length: { maximum: 200 }
  validates :distillery, :region, :style, length: { maximum: 200 }
  validates :abv, numericality: { greater_than: 0, less_than: 100 }, allow_nil: true
  validates :slug, presence: true, uniqueness: true
  validate :label_image_is_valid
  validate :pinned_label_image_is_valid

  before_validation :generate_slug, on: :create
  before_save :set_name_key
  before_update :recheck_identity, if: -> { %w[name distillery style region abv].intersect?(changed) }

  # Public URLs use the slug ("/bottles/eagle-rare-10-buffalo-trace").
  def to_param = slug

  # ---- Finding a bottle by what someone typed -------------------------------
  #
  # Word-based, not substring: "bardstown silver oak" finds "Bardstown Bourbon
  # Company Collaborative Series Silver Oak". Names are compared through their
  # keys (Bottles::NameKey), against the bottle's own key and every alias.

  # One ranked candidate. relation is :same, :likely or :similar (see
  # Bottles::NameKey.compare); conflict says why a variant is only similar.
  # judged is the optional second opinion ("same", "different", "unsure";
  # see Bottles::SameBottleJudge), nil when none was asked for or given.
  Match = Struct.new(:bottle, :score, :relation, :conflict, :matched_key, :judged, keyword_init: true) do
    def same? = relation == :same
    def likely? = relation == :likely

    # Shown as "This looks like the same bottle": the same key, or judged so.
    def recommended? = same? || judged == "same"
  end

  # Lowest score an as-you-type search result may have.
  SEARCH_MIN_SCORE = 0.45
  # How many keys the SQL step hands to the scorer.
  MATCH_POOL = 200

  # Ranked candidates for a typed name, best first. Two queries however many
  # bottles match: one for candidate keys, one for the bottles.
  #
  # search: true is the as-you-type mode: a typed word may be the start of a
  # word, and anything scoring SEARCH_MIN_SCORE or better is returned.
  # Otherwise (the duplicate check) only :same, :likely and :similar
  # candidates come back.
  def self.match(term, distillery: nil, limit: 5, search: false, except: nil)
    keys = [ Bottles::NameKey.key(term), Bottles::NameKey.key(term, distillery) ].uniq.reject(&:blank?)
    return [] if keys.empty?

    best = {}
    candidate_keys(keys.last).each do |bottle_id, candidate_key, similarity|
      next if except && bottle_id == except.id

      keys.each do |typed|
        result = Bottles::NameKey.compare(typed, candidate_key, similarity: similarity, prefix: search)
        next if search ? result.score < SEARCH_MIN_SCORE : result.relation == :different
        next if best[bottle_id] && best[bottle_id][0].score >= result.score

        best[bottle_id] = [ result, candidate_key ]
      end
    end

    top = best.sort_by { |bottle_id, (result, _)| [ -result.score, bottle_id ] }.first(limit)
    bottles = where(id: top.map(&:first)).index_by(&:id)
    top.filter_map do |bottle_id, (result, candidate_key)|
      bottle = bottles[bottle_id] or next
      Match.new(bottle: bottle, score: result.score, relation: result.relation,
                conflict: result.conflict, matched_key: candidate_key)
    end
  end

  # [bottle_id, key, word_similarity] rows worth scoring: a key that contains
  # one of the typed words, or is trigram-close to the whole typed key (typos).
  # A bottle offers its full key (name + distillery), its name alone, and each
  # alias. Both tables are read through their trigram indexes.
  def self.candidate_keys(typed_key)
    words = typed_key.split.uniq.first(8)
    return [] if words.empty?

    binds = { key: typed_key }
    likes = words.each_with_index.map do |word, i|
      binds[:"w#{i}"] = "%#{sanitize_sql_like(word)}%"
      "k LIKE :w#{i}"
    end
    hits = likes.map { |like| "(CASE WHEN #{like} THEN 1 ELSE 0 END)" }.join(" + ")
    filter = "(#{likes.join(' OR ')} OR :key <% k)"
    sql = <<~SQL
      SELECT bottle_id, name, k, word_similarity(:key, k) AS similarity, #{hits} AS hits
      FROM (
        SELECT id AS bottle_id, name, name_key AS k FROM bottles
        UNION ALL
        SELECT bottle_id, NULL, normalized FROM bottle_aliases
      ) keys
      WHERE #{filter}
      ORDER BY hits DESC, similarity DESC
      LIMIT #{MATCH_POOL}
    SQL
    connection.select_rows(sanitize_sql_array([ sql, binds ]), "Bottle match").flat_map do |bottle_id, name, key, similarity, _|
      rows = [ [ bottle_id, key, similarity.to_f ] ]
      # The name without its distillery, so "Eagle Rare 10" is the same bottle
      # as "Eagle Rare 10" from Buffalo Trace.
      name_only = name && Bottles::NameKey.key(name)
      rows << [ bottle_id, name_only, nil ] if name_only.present? && name_only != key
      rows
    end
  end

  # The matcher as a relation, for pages that sort and paginate their own way
  # (/reviews). Same finder as the autocomplete.
  def self.search(term)
    return none if term.blank?

    where(id: match(term, limit: MATCH_POOL, search: true).map { |m| m.bottle.id })
  end

  # Bottles that belong on the public tasting record: everything a member
  # added, and any imported bottle once it has a review.
  scope :on_the_record, -> {
    where("bottles.source IS NULL OR EXISTS (SELECT 1 FROM reviews WHERE reviews.bottle_id = bottles.id)")
  }

  # Aggregate columns (avg_rating, reviewers) computed in SQL with the SAME
  # latest-per-user semantics as #average_rating, one query for a whole page
  # of rows, and sortable. Rows respond to #avg_rating / #reviewers.
  scope :with_score, -> {
    select("bottles.*, agg.avg_rating, agg.reviewers").joins(<<~SQL)
      LEFT JOIN LATERAL (
        SELECT AVG(latest.rating) AS avg_rating, COUNT(*) AS reviewers
        FROM (
          SELECT DISTINCT ON (user_id) rating
          FROM reviews WHERE reviews.bottle_id = bottles.id
          ORDER BY user_id, created_at DESC, id DESC
        ) latest
      ) agg ON TRUE
    SQL
  }

  SORTS = {
    "top"      => "agg.avg_rating DESC NULLS LAST, bottles.name ASC",
    "reviewed" => "agg.reviewers DESC, bottles.name ASC",
    "az"       => "bottles.name ASC",
    "newest"   => "bottles.created_at DESC"
  }.freeze

  # Aggregated flavor families across every tasting of this bottle,
  # the community's palate, summed from Review#flavor_profile.
  def flavor_profile
    reviews.map(&:flavor_profile).each_with_object(Hash.new(0)) do |profile, sum|
      profile.each { |family, n| sum[family] += n }
    end
  end

  # What people actually paid, outlier-proof: median alone for thin data,
  # the interquartile range ("most paid $45-60") once 4+ prices exist.
  # Region-aware buckets are a possible later refinement.
  def price_summary
    prices = reviews.where.not(price_paid: nil).order(:price_paid).pluck(:price_paid).map(&:to_f)
    return nil if prices.empty?
    return { median: percentile(prices, 0.5), count: prices.size } if prices.size < 4

    { low: percentile(prices, 0.25), high: percentile(prices, 0.75), count: prices.size }
  end

  # The community's most-used descriptor words across this bottle's
  # tastings, the left rail's tag cloud.
  def top_descriptors(limit = 5)
    reviews.flat_map { |r| r.descriptor_tags.keys }.tally
           .sort_by { |word, n| [ -n, word ] }.first(limit).map(&:first)
  end

  def display_name
    [ name, distillery ].compact_blank.join(", ")
  end

  # Starting points for a deck's pour list, drawn from real tastings.
  #
  # These are the ROOM's number and the ROOM's words, not the deck author's, so
  # they only ever prefill an EMPTY field on the deck form, where the author
  # sees them and edits from there. They are deliberately not a render-time
  # fallback the way origin and style are: origin and style are facts about the
  # bottle, while price and tasting notes are market data and opinion, and
  # printing those on a deck page unread would put words in the author's mouth.
  #
  # Nothing flows the other way. A deck author's edits live on their pour row;
  # the bottle's own page stays the record of the bottle.
  def suggested_price
    summary = price_summary
    return if summary.blank?

    value = summary[:median] || ((summary[:low] + summary[:high]) / 2.0)
    "$#{value.round}"
  end

  def suggested_notes(limit = 5)
    words = top_descriptors(limit)
    return if words.empty?

    "#{words.map(&:capitalize).join(', ')}."
  end

  # Where the bottle comes from, as one line.
  #
  # Distillery and region overlap constantly in real entries, and usually only
  # PARTLY: a real row here has distillery "Hikari Distillery (Hikari Shuzo),
  # Fukuoka, Kyushu" and region "Japan, Fukuoka, Kyushu". Joining those prints
  # the place twice, and a substring test can't catch it because neither
  # contains the other. So dedupe comma-separated parts, keeping first
  # appearance and order: the example yields "Hikari Distillery (Hikari
  # Shuzo), Fukuoka, Kyushu, Japan".
  def origin_line
    parts = [ distillery, region ].compact_blank.flat_map { |value| value.split(",") }
                                  .map(&:strip).reject(&:blank?)
    parts.uniq { |part| part.downcase }.join(", ")
  end

  # The public score: each reviewer counts once, via their latest tasting
  # (re-tastes at events arrive in Phase 2 and refresh their contribution).
  def average_rating
    latest_per_user.average(:rating)&.to_f&.round(2)
  end

  def reviewer_count
    reviews.distinct.count(:user_id)
  end

  # Each PUBLIC society's collective take on this bottle, from its event
  # reviews, same latest-per-member math as the society board, so a
  # re-taster refreshes their contribution instead of double-voting.
  # Rows respond to #verdict_avg / #verdict_reviewers.
  def society_verdicts
    latest_per_member = <<~SQL
      INNER JOIN (
        SELECT DISTINCT ON (reviews.user_id, events.society_id) reviews.id
        FROM reviews
        INNER JOIN events ON events.id = reviews.event_id
        WHERE reviews.bottle_id = #{id.to_i}
        ORDER BY reviews.user_id, events.society_id, reviews.created_at DESC, reviews.id DESC
      ) latest ON latest.id = reviews.id
    SQL
    Society.public_societies
      .joins(events: :reviews).joins(latest_per_member)
      .where(reviews: { bottle_id: id })
      .select("societies.*, AVG(reviews.rating) AS verdict_avg, COUNT(DISTINCT reviews.user_id) AS verdict_reviewers")
      .group("societies.id")
      .order(Arel.sql("verdict_avg DESC, societies.name ASC"))
  end

  # /bottles/<slug> image: pin > top-rated review hero (ties: votes, newest)
  # > creator's label_image > nil (view falls back to the SVG placeholder).
  def display_image
    # Memoized, every call site checks presence then renders, and the lookup
    # costs two queries. defined? because nil (imageless bottle) is a valid
    # cached answer.
    return @display_image if defined?(@display_image)

    @display_image =
      if pinned_label_image.attached?
        pinned_label_image
      else
        candidate = reviews.joins(:images_attachments)
                            .distinct
                            .order(rating: :desc, votes_count: :desc, created_at: :desc)
                            .first
        candidate&.hero_image || (label_image.attached? ? label_image : nil)
      end
  end

  # Sets the same memo #display_image reads, lets batch preloading (see
  # .preload_display_images) hand a bottle its precomputed answer so the
  # reader never falls through to the per-bottle query path. nil is a valid
  # assigned value (imageless bottle), same as the lazy path.
  def display_image=(img)
    @display_image = img
  end

  # Batch version of #display_image for list pages: one query to find each
  # bottle's top review-with-images (same DISTINCT ON tie-break order as the
  # instance method, rating desc, votes_count desc, created_at desc), one
  # query to preload those candidate reviews' image attachments, then an
  # in-memory walk assigning each bottle's memoized #display_image.
  #
  # Callers must preload pinned_label_image/label_image attachments on the
  # collection themselves (e.g. .with_attached_pinned_label_image
  # .with_attached_label_image) so the attached? checks below don't query.
  def self.preload_display_images(bottles)
    bottles = bottles.to_a
    return bottles if bottles.empty?

    ids = bottles.map(&:id)

    candidates_by_bottle_id =
      Review.joins(:images_attachments)
            .where(bottle_id: ids)
            .select("DISTINCT ON (reviews.bottle_id) reviews.*")
            .order("reviews.bottle_id, reviews.rating DESC, reviews.votes_count DESC, reviews.created_at DESC")
            .index_by(&:bottle_id)

    ActiveRecord::Associations::Preloader.new(
      records: candidates_by_bottle_id.values,
      associations: { images_attachments: :blob }
    ).call

    bottles.each do |bottle|
      bottle.display_image =
        if bottle.pinned_label_image.attached?
          bottle.pinned_label_image
        else
          candidate = candidates_by_bottle_id[bottle.id]
          candidate&.hero_image || (bottle.label_image.attached? ? bottle.label_image : nil)
        end
    end

    bottles
  end

  private

  # Both label attachments share Review's image rules: same size cap, same
  # allowed types. Any signed-in user can upload label_image (add-a-bottle
  # form), so it needs the same guardrails as review photos.
  def label_image_is_valid
    validate_image_attachment(:label_image, label_image)
  end

  def pinned_label_image_is_valid
    validate_image_attachment(:pinned_label_image, pinned_label_image)
  end

  def validate_image_attachment(attribute, attachment)
    return unless attachment.attached?

    unless attachment.content_type.in?(Review::ALLOWED_IMAGE_TYPES)
      errors.add(attribute, "must be an image (JPEG, PNG, GIF, or WEBP)")
    end
    if attachment.byte_size > Review::MAX_IMAGE_SIZE
      errors.add(attribute, "must be #{Review::MAX_IMAGE_SIZE / 1.megabyte}MB or smaller")
    end
  end

  def percentile(sorted, p)
    idx = (sorted.size - 1) * p
    lo, hi = sorted[idx.floor], sorted[idx.ceil]
    lo + (hi - lo) * (idx - idx.floor)
  end

  def latest_per_user
    reviews.where(
      id: reviews.select("DISTINCT ON (user_id) id").order(:user_id, created_at: :desc, id: :desc)
    )
  end

  def generate_slug
    return if slug.present? || name.blank?

    base = [ name, distillery ].compact_blank.join(" ").parameterize
    candidate = base
    n = 1
    candidate = "#{base}-#{n += 1}" while Bottle.exists?(slug: candidate) || BottleSlugRedirect.exists?(slug: candidate)
    self.slug = candidate
  end

  def recheck_identity
    self.catalog_checked_at = nil
    self.catalog_checked_by = nil
  end

  def set_name_key
    self.name_key = Bottles::NameKey.key(name, distillery)
  end
end
