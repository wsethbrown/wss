class BottlesController < ApplicationController
  include RateLimitedResponses

  # How many candidates the add-a-bottle form offers.
  NEAR_MATCH_LIMIT = 5
  # How many "fill in" suggestions the form offers from the reference list.
  REFERENCE_SUGGESTIONS = 3
  # Typed-as-you-go lookups a member may make. The form waits between
  # keystrokes, so real typing stays far below this.
  REFERENCE_LIMIT = 90
  REFERENCE_WINDOW = 1.minute
  # "Did you mean" choices a member may make. Each can save an alias, so the
  # limit keeps a script from filling the alias list; picking bottles by hand
  # stays far below it.
  USE_LIMIT = 30
  USE_WINDOW = 1.hour

  before_action :authenticate_user!, only: [ :new, :create, :use, :reference ]
  rate_limit to: REFERENCE_LIMIT, within: REFERENCE_WINDOW, only: :reference, store: RateLimitStore,
             name: "bottle-reference-user", by: -> { "user-#{current_user.id}" },
             with: -> { rate_limit_response("user") }

  rate_limit to: USE_LIMIT, within: USE_WINDOW, only: :use, store: RateLimitStore,
             name: "bottle-use-user", by: -> { "user-#{current_user.id}" },
             with: -> { rate_limit_response("user") }

  rate_limit to: 10, within: 1.hour, only: :create, store: RateLimitStore,
             name: "new-bottle-photo", if: -> { params[:bottle].is_a?(ActionController::Parameters) && params[:bottle][:label_image].present? },
             by: -> { "user-#{current_user.id}" }, with: -> { rate_limit_response("user") }

  def show
    @bottle = Bottle.find_by(slug: params[:id])
    return redirect_merged_bottle if @bottle.nil?

    ratings = Bottles::Ratings.new(@bottle)
    @my_review = current_user && @bottle.reviews.find_by(user: current_user, event_id: nil)
    @eligible_events = current_user ? @bottle.review_events_for(current_user) : []
    @setting = params[:setting].presence_in(%w[events outside])
    @review_count = @bottle.reviews.count
    @event_count = @bottle.reviews.where.not(event_id: nil).count
    reviews = @bottle.reviews
    reviews = reviews.where.not(event_id: nil) if @setting == "events"
    reviews = reviews.where(event_id: nil) if @setting == "outside"
    @reviews = tasting_page(reviews)
    @counting_ids = @bottle.reviews.where(id: ratings.current_ids).where(id: @reviews.map(&:id)).ids.to_set
    @society_verdicts = ratings.societies.to_a
    @nights = ratings.nights.to_a
    @verdict_reviews = Review.at_revealed_events
                             .where(bottle: @bottle, events: { society_id: @society_verdicts.map(&:id) })
                             .select("DISTINCT ON (events.society_id, reviews.user_id) reviews.*, events.society_id AS rating_society_id")
                             .order("events.society_id, reviews.user_id, reviews.created_at DESC, reviews.id DESC")
                             .group_by(&:rating_society_id)
  end

  def verdict
    @bottle = Bottle.find_by!(slug: params[:id])
    ratings = Bottles::Ratings.new(@bottle)
    @verdict = ratings.societies.find(params[:society_id])
    @society = @verdict
    @nights = ratings.nights(society: @society).to_a
    records = @bottle.reviews.where(event_id: @nights.map(&:id))
    @review_count = records.count
    @history = params[:history] == "all"
    current = ratings.current_ids(society: @society)
    @reviews = tasting_page(@history ? records : records.where(id: current))
    @counting_ids = records.where(id: current).where(id: @reviews.map(&:id)).ids.to_set
  end

  def search
    bottles = Bottle.match(params[:q], limit: 8, search: true).map(&:bottle)
    ActiveRecord::Associations::Preloader.new(records: bottles, associations: { pinned_label_image_attachment: :blob }).call
    render json: bottles.map { |b|
      fields = {
        id: b.id, name: b.name, display_name: b.display_name,
        # Prefill fodder for the deck pour form, so an admin doesn't retype
        # what the catalog already knows (bottle_search#autofill).
        origin: b.origin_line, style: b.style,
        detail: helpers.meta_line(b.style, ("#{helpers.number_with_precision(b.abv, precision: 1, strip_insignificant_zeros: true)}% ABV" if b.abv)),
        price: b.suggested_price, notes: b.suggested_notes,
        url: bottle_path(b), review_url: new_bottle_review_path(b)
      }
      if (photo = helpers.catalog_photo_url(b))
        fields[:photo_url] = photo
      end
      fields
    }
  end

  # "Fill in" suggestions for the name being typed on the add-a-bottle form:
  # real bottle names from the hidden reference list (ReferenceBottle), with
  # what fills the form. Nothing here is a bottle and nothing is created; the
  # member reviews the form and submits it through the usual duplicate check.
  # The response never says which list a name came from.
  #
  # Existing bottles come first: when the catalog already has what was typed
  # nothing is offered, and a reference name the catalog already has is left
  # out. Three queries however many rows match.
  def reference
    typed = params[:q].to_s.squish.first(200)
    return render(json: []) if typed.length < 3

    existing = Bottle.match(typed, distillery: params[:distillery].to_s.squish.first(200).presence,
                            limit: NEAR_MATCH_LIMIT, search: true)
    if existing.any? { |match| match.same? || match.likely? }
      Rails.logger.info "Reference suggestions not offered to user #{current_user.id}: the catalog has a match (bottle #{existing.first.bottle.id})"
      return render(json: [])
    end

    offered = ReferenceBottle.suggest(typed, limit: REFERENCE_SUGGESTIONS + existing.size)
                             .reject { |suggestion| on_the_shelf?(suggestion, existing) }.first(REFERENCE_SUGGESTIONS)
    Rails.logger.info "Reference suggestions for user #{current_user.id}: #{offered.size} offered"
    render json: offered.map { |suggestion|
      abv = suggestion.abv
      fields = { name: suggestion.name, distillery: suggestion.distillery, style: suggestion.style, abv: abv&.to_s }
      fields[:region] = suggestion.region if suggestion.region.present?
      if params[:picker] == "1"
        token = Rails.application.message_verifier(:bottle_suggestion).generate(fields, expires_in: 1.hour, purpose: :prefill)
        fields[:suggestion] = token
      end
      if (asset = Bottles::Photographs.asset(suggestion))
        fields[:photo_url] = helpers.image_path(asset)
      end
      { **fields,
        detail: helpers.meta_line(suggestion.style, (suggestion.age ? "#{suggestion.age} year" : nil),
                                  (abv ? "#{helpers.number_with_precision(abv, precision: 1, strip_insignificant_zeros: true)}% ABV" : nil)) }
    }
  end

  def new
    @bottle = Bottle.new(name: params[:name])
    if params[:suggestion].present?
      fields = Rails.application.message_verifier(:bottle_suggestion).verified(params[:suggestion], purpose: :prefill)
      if fields
        @bottle.assign_attributes(fields)
        @prefilled = true
      end
    end
    @return_to = safe_return_to
    @near_matches = near_matches_for(@bottle)
  end

  def create
    @bottle = Bottle.new(bottle_params.except(:label_image))
    @bottle.name = @bottle.name.to_s.squish
    @bottle.created_by = current_user
    @return_to = safe_return_to

    # Soft dedup, with the matcher the autocomplete uses. The member can pick
    # an existing bottle instead (#use), or confirm theirs is different.
    confirmed = params[:confirmed_duplicate] == "1"
    @near_matches = confirmed ? [] : with_second_opinion(near_matches_for(@bottle), @bottle)
    if @near_matches.any?
      render :new, status: :unprocessable_entity
      return
    end

    if (file = bottle_params[:label_image].presence)
      begin
        Bottles::PhotoUpload.build(bottle: @bottle, user: current_user, file: file, consent: params[:consent])
      rescue Bottles::PhotoUpload::Invalid => e
        @bottle.errors.add(:base, e.message)
        return render :new, status: :unprocessable_entity
      end
    end

    # Serialize simultaneous submissions of the same name, including a second
    # submission after the duplicate warning. Distinct strengths stay separate.
    saved = Bottle.transaction do
      lock_key = Digest::SHA256.digest(@bottle.name.downcase).unpack1("q>")
      Bottle.connection.exec_query("SELECT pg_advisory_xact_lock($1::bigint)::text", "Lock bottle name", [ lock_key ])
      @exact = Bottle.uncached do
        Bottle.where("lower(btrim(name)) = lower(?)", @bottle.name).detect do |other|
          (@bottle.distillery.blank? || other.distillery.blank? || @bottle.distillery.strip.casecmp?(other.distillery.strip)) &&
            (@bottle.abv.blank? || other.abv.blank? || @bottle.abv == other.abv)
        end
      end
      !@exact && @bottle.save
    end
    if @exact
      redirect_to bottle_destination(@exact), notice: "#{@exact.name} is already on the shelf."
    elsif saved
      Rails.logger.info "Bottle #{@bottle.id} created by user #{current_user.id}" \
                        "#{' after confirming it is not an existing bottle' if confirmed}" \
                        "#{' (form filled in from the reference list)' if params[:reference_fill] == '1'}"
      notice = "#{@bottle.name} is on the shelf."
      notice += " Your photo is waiting for staff review." if file
      redirect_to bottle_destination(@bottle), notice: notice
    else
      render :new, status: :unprocessable_entity
    end
  end

  # "Did you mean" answered yes: the member picked an existing bottle instead
  # of adding theirs. What they typed becomes an alias of that bottle, so the
  # next person who types it matches directly. Nothing is created or merged.
  def use
    @bottle = Bottle.find_by!(slug: params[:id])
    record_member_alias(@bottle, params[:typed_name], params[:typed_distillery])

    @return_to = safe_return_to
    redirect_to bottle_destination(@bottle), notice: "#{@bottle.name} is already on the shelf."
  end

  private

  def tasting_page(records)
    records.preload(:user, event: [ :society, :event_bottles, :presentation ])
           .order(created_at: :desc, id: :desc).page(params[:page]).per(10)
  end

  def bottle_destination(bottle)
    if @return_to&.match?(%r{\A/societies/\d+/events/\d+\z})
      "#{@return_to}?selected_bottle=#{bottle.id}#add-pour"
    elsif params[:review] == "1"
      new_bottle_review_path(bottle)
    else
      @return_to || bottle_path(bottle)
    end
  end

  # /bottles/<slug of a bottle that was merged away> goes to the kept bottle.
  def redirect_merged_bottle
    kept = BottleSlugRedirect.includes(:bottle).find_by(slug: params[:id])&.bottle
    raise ActiveRecord::RecordNotFound unless kept

    redirect_to bottle_path(kept), status: :moved_permanently
  end

  # Whether a reference name is a bottle the catalog already has (the same
  # words, or a likely match with nothing in conflict). Compared in memory
  # against the catalog candidates already loaded for the typed name.
  def on_the_shelf?(suggestion, existing)
    existing.any? do |match|
      result = Bottles::NameKey.compare(suggestion.name_key, match.matched_key)
      result.relation == :same || result.relation == :likely
    end
  end

  # Candidates for the name on the form, best first. Blank names skip the
  # check so validation can say the name is missing.
  def near_matches_for(bottle)
    return [] if bottle.name.blank?

    matches = Bottle.match(bottle.name, distillery: bottle.distillery, limit: NEAR_MATCH_LIMIT)
    matches.each do |match|
      next unless bottle.abv && match.bottle.abv && bottle.abv != match.bottle.abv

      match.conflict = :hard
      match.relation = :similar
    end
    return [] if matches.empty?

    # A different age, proof or variant on both sides ("Springbank 15" beside
    # "Springbank 10") is a different product. Those are listed as similar
    # when something closer is, but alone they never interrupt.
    if matches.all? { |m| m.conflict == :hard }
      Rails.logger.info "Bottle near-match not shown to user #{current_user.id}: #{matches.size} candidates " \
                        "(bottles #{matches.map { |m| m.bottle.id }.join(', ')}) all differ by age, proof or variant"
      return []
    end

    Rails.logger.info "Bottle near-match shown to user #{current_user.id}: #{matches.size} candidates " \
                      "(bottles #{matches.map { |m| m.bottle.id }.join(', ')}), best is #{matches.first.relation}"
    matches
  end

  # The uncertain middle: no candidate has the same key, and some are not
  # ruled out by a different age, proof or variant. A Claude model is asked
  # whether the typed bottle is one of those (when ANTHROPIC_API_KEY is set);
  # a candidate it calls the same moves to the top as the recommended choice.
  # It only reorders: the member's click still decides, and with no answer the
  # matcher's order stands.
  def with_second_opinion(matches, bottle)
    return matches if matches.empty? || matches.any?(&:same?)

    uncertain = matches.reject { |m| m.conflict == :hard }
    verdicts = Bottles::SameBottleJudge.call(
      typed: { name: bottle.name, distillery: bottle.distillery, style: bottle.style, abv: bottle.abv },
      candidates: uncertain.map(&:bottle)
    )
    return matches if verdicts.empty?

    matches.each { |m| m.judged = verdicts[m.bottle.id]&.verdict }
    recommended, rest = matches.partition(&:recommended?)
    Rails.logger.info "Bottle near-match second opinion for user #{current_user.id}: " \
                      "#{recommended.size} of #{uncertain.size} candidates judged the same bottle " \
                      "(bottles #{recommended.map { |m| m.bottle.id }.join(', ').presence || 'none'})"
    recommended + rest
  end

  # Saves the typed name as a member alias when it plausibly is this bottle
  # and says something the bottle's own names do not. Anything else is a
  # logged no-op: an alias must never attach an unrelated name to a bottle.
  def record_member_alias(bottle, typed_name, typed_distillery)
    typed_name = typed_name.to_s.squish.first(200)
    skipped = ->(why) { Rails.logger.info "Bottle alias not recorded for bottle #{bottle.id} by user #{current_user.id}: #{why}" }
    return skipped.call("no name was typed") if typed_name.blank?

    match = Bottle.match(typed_name, distillery: typed_distillery, limit: NEAR_MATCH_LIMIT).find { |m| m.bottle == bottle }
    return skipped.call("the typed name is not a match for this bottle") if match.nil? || match.conflict == :hard
    return skipped.call("the bottle already answers to that name") if match.same?

    bottle_alias = bottle.aliases.new(name: typed_name, source: "member", created_by: current_user)
    if bottle_alias.save
      Rails.logger.info "Bottle alias recorded: alias #{bottle_alias.id} on bottle #{bottle.id} by user #{current_user.id} (source member)"
    else
      skipped.call(bottle_alias.errors.full_messages.to_sentence)
    end
  end

  def bottle_params
    params.require(:bottle).permit(:name, :distillery, :region, :style, :abv, :label_image)
  end

  # Only same-app paths may round-trip through the add-a-bottle flow (e.g.
  # back to an event's pour list). "//host" and absolute URLs are dropped.
  def safe_return_to
    path = params[:return_to].to_s
    path if path.start_with?("/") && !path.start_with?("//")
  end
end
