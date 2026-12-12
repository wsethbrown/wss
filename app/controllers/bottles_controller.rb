class BottlesController < ApplicationController
  # How many candidates the add-a-bottle form offers.
  NEAR_MATCH_LIMIT = 5

  before_action :authenticate_user!, only: [ :new, :create, :use ]

  def show
    @bottle = Bottle.find_by(slug: params[:id])
    return redirect_merged_bottle if @bottle.nil?

    @reviews = @bottle.reviews.includes(:user, event: [ :society, :event_bottles ]).order(votes_count: :desc, created_at: :desc).page(params[:page]).per(10)
    @my_review = current_user && @bottle.reviews.find_by(user: current_user, event_id: nil)
    # Society verdict cards lead the Tastings list. The expandable member
    # rows show every event review (the aggregate itself dedups re-tastes).
    @society_verdicts = @bottle.society_verdicts
    @verdict_reviews = Review.joins(:event)
                             .where(bottle_id: @bottle.id, events: { society_id: @society_verdicts.map(&:id) })
                             .includes(:user, :event).recent_first
                             .group_by { |r| r.event.society_id }
  end

  # A society's verdict on one bottle: the aggregate up top, every
  # individual tasting card below. Private societies 404, same veil as
  # everywhere else.
  def verdict
    @bottle = Bottle.find_by!(slug: params[:id])
    @society = Society.public_societies.find(params[:society_id])
    @verdict = @bottle.society_verdicts.find { |s| s.id == @society.id }
    raise ActiveRecord::RecordNotFound unless @verdict
    @reviews = @bottle.reviews.joins(:event).where(events: { society_id: @society.id })
                      .includes(:user, event: [ :society, :event_bottles ])
                      .order(created_at: :desc)
  end

  def search
    bottles = Bottle.match(params[:q], limit: 8, search: true).map(&:bottle)
    render json: bottles.map { |b|
      { id: b.id, name: b.name, display_name: b.display_name,
        # Prefill fodder for the deck pour form, so an admin doesn't retype
        # what the catalog already knows (bottle_search#autofill).
        origin: b.origin_line, style: b.style,
        price: b.suggested_price, notes: b.suggested_notes,
        url: bottle_path(b), review_url: new_bottle_review_path(b) }
    }
  end

  def new
    @bottle = Bottle.new(name: params[:name])
    @return_to = safe_return_to
    @near_matches = near_matches_for(@bottle)
  end

  def create
    @bottle = Bottle.new(bottle_params)
    @bottle.created_by = current_user
    @return_to = safe_return_to

    # Soft dedup, with the matcher the autocomplete uses. The member can pick
    # an existing bottle instead (#use), or confirm theirs is different.
    confirmed = params[:confirmed_duplicate] == "1"
    @near_matches = confirmed ? [] : near_matches_for(@bottle)
    if @near_matches.any?
      render :new, status: :unprocessable_entity
      return
    end

    if @bottle.save
      Rails.logger.info "Bottle #{@bottle.id} created by user #{current_user.id}" \
                        "#{' after confirming it is not an existing bottle' if confirmed}"
      if @return_to
        redirect_to @return_to, notice: "#{@bottle.name} is on the shelf."
      else
        redirect_to bottle_path(@bottle), notice: "#{@bottle.name} is on the shelf. Add your tasting."
      end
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

    if (return_to = safe_return_to)
      redirect_to return_to, notice: "#{@bottle.name} is already on the shelf."
    else
      redirect_to bottle_path(@bottle), notice: "#{@bottle.name} is already on the shelf. Add your tasting."
    end
  end

  private

  # /bottles/<slug of a bottle that was merged away> goes to the kept bottle.
  def redirect_merged_bottle
    kept = BottleSlugRedirect.includes(:bottle).find_by(slug: params[:id])&.bottle
    raise ActiveRecord::RecordNotFound unless kept

    redirect_to bottle_path(kept), status: :moved_permanently
  end

  # Candidates for the name on the form, best first. Blank names skip the
  # check so validation can say the name is missing.
  def near_matches_for(bottle)
    return [] if bottle.name.blank?

    matches = Bottle.match(bottle.name, distillery: bottle.distillery, limit: NEAR_MATCH_LIMIT)
    if matches.any?
      Rails.logger.info "Bottle near-match shown to user #{current_user.id}: #{matches.size} candidates " \
                        "(bottles #{matches.map { |m| m.bottle.id }.join(', ')}), best is #{matches.first.relation}"
    end
    matches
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
