# A real bottle name from a public trade listing (see Bottles::Reference).
#
# This is a hidden help list, not the catalog. A row here is never a Bottle:
# it has no page, no reviews, and nothing public lists it, links to it or names
# where it came from. Suggestions help signed-in members identify a bottle
# and staff check a submission against trade records.
class ReferenceBottle < ApplicationRecord
  SOURCES = { "ct" => "Connecticut brand registrations", "or" => "Oregon price list", "world" => "WSS international selections" }.freeze
  # How many rows the SQL step hands to the scorer.
  MATCH_POOL = 200
  # Lowest score a suggestion may have (the matcher's "similar" line).
  MIN_SCORE = Bottles::NameKey::SIMILAR_MIN

  validates :name, :raw_name, :source_ref, presence: true
  validates :source, inclusion: { in: SOURCES.keys }

  before_save { self.name_key = Bottles::NameKey.key(name) }

  # One suggestion: a name with what the lists know about it. Rows that are
  # the same product (the same key, with no age or proof that disagrees) are
  # folded into one, so a bottle listed in three sizes is offered once.
  Suggestion = Struct.new(:name, :producer, :region, :style, :age, :proof, :score, :sources, :name_key, keyword_init: true) do
    def abv = proof && (proof / 2).round(1)

    # A producer that is a distillery by its own name. A registrant is often an
    # importer, which must not be written into a bottle's distillery field.
    def distillery = producer.to_s.match?(/distill/i) ? producer : nil

    def absorbs?(row)
      # Some registrations put the region after "whisky" instead of before.
      # Only discard that redundant word when both styles confirm the region.
      left, right = [ name_key, row.name_key ].map do |key|
        key = "hibiki japanese harmony" if key == "suntory hibiki harmony"
        key.split.sort
      end
      region = style.to_s.split.first
      if %w[Irish Canadian Japanese].include?(region) && region == row.style.to_s.split.first
        left.delete(region.downcase)
        right.delete(region.downcase)
      end
      left == right && [ [ age, row.age ], [ proof, row.proof ] ].all? { |a, b| a.nil? || b.nil? || a == b }
    end

    def absorb(row)
      if row.source == "world"
        self.name_key = row.name_key
        self.name = row.name
        self.style = row.style
        self.region = row.category
      end
      self.age ||= row.age
      self.proof ||= row.proof
      self.style ||= row.style
      self.producer ||= row.producer
      sources << row.source unless sources.include?(row.source)
    end
  end

  # Ranked suggestions for a typed name, best first, with the matcher the
  # catalog uses (Bottles::NameKey.compare: word coverage plus trigram
  # similarity), so "bardstown silver oak" finds the long official name. A
  # different age or proof is a different suggestion. One query. Names the
  # cleaner could not fully read (NameCleaner.unexplained?) are left out.
  #
  # search: true lets a typed word be the start of a word (as-you-type).
  def self.suggest(term, limit: 3, search: true)
    typed = Bottles::NameKey.key(term)
    return [] if typed.blank?

    scored = candidates(typed).filter_map do |row|
      # A name that still holds a trade code nobody can read is never offered.
      next if row.source != "world" && Bottles::Reference::NameCleaner.unexplained?(row.name)

      # Quarantine known truncated or misspelled listings. Keep the raw
      # record intact so a corrected upstream listing becomes eligible.
      next if row.name.match?(/\Aredbeast lustau\b|\bwhi\z/i)

      result = Bottles::NameKey.compare(typed, row.name_key, similarity: row[:similarity].to_f, prefix: search)
      [ result.score, row ] if result.score >= MIN_SCORE
    end
    # Best score first; prefer a curated name, then a standard bottle with the most facts.
    ordered = scored.sort_by { |score, row| [ -score, row.source == "world" ? 0 : 1, row.size_ml == 750 ? 0 : 1, row.proof ? 0 : 1, row.id ] }

    ordered.each_with_object([]) do |(score, row), suggestions|
      if (same = suggestions.find { |s| s.absorbs?(row) })
        same.absorb(row)
      else
        suggestions << Suggestion.new(name: row.name, region: (row.category if row.source == "world"), producer: row.producer, style: row.style, age: row.age,
                                      proof: row.proof, score: score, sources: [ row.source ], name_key: row.name_key)
      end
    end.then do |suggestions|
      # This registration identifies only the brand. Offer the actual releases.
      if suggestions.any? { |s| s.sources.include?("world") && s.name.start_with?("Connemara ") }
        suggestions.reject! { |s| s.name == "Connemara Whisky-Irish" }
      end
      suggestions.first(limit)
    end
  end

  # Rows worth scoring: a key that contains one of the typed words, or is
  # trigram-close to the whole typed key. Read through the trigram index.
  def self.candidates(typed_key)
    words = typed_key.split.uniq.first(8)
    binds = { key: typed_key }
    likes = words.each_with_index.map do |word, i|
      binds[:"w#{i}"] = "%#{sanitize_sql_like(word)}%"
      "name_key LIKE :w#{i}"
    end
    hits = likes.map { |like| "(CASE WHEN #{like} THEN 1 ELSE 0 END)" }.join(" + ")
    select("reference_bottles.*", sanitize_sql_array([ "word_similarity(:key, name_key) AS similarity, #{hits} AS hits", binds ]))
      .where(sanitize_sql_array([ "(#{likes.join(' OR ')} OR :key <% name_key)", binds ]))
      .order(Arel.sql("hits DESC, similarity DESC, id ASC")).limit(MATCH_POOL).to_a
  end
end
