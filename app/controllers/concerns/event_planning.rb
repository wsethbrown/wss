module EventPlanning
  extend ActiveSupport::Concern

  private

  def drafts
    EventDraft.where(user: current_user, society: @society)
  end

  def load_draft
    @draft = drafts.find(params[:draft_id])
    @event = @draft.build_event
    @lineup = @draft.lineup
  end

  def prepare_plan
    @society = Society.find(params[:society_id])
    authorize Event.new(society: @society), :create?
    return publish_plan if params[:intent] == "publish"
    return plan_owned_deck if params[:intent] == "from_deck"

    @draft = params[:draft_id].present? ? drafts.find(params[:draft_id]) : drafts.new
    if @draft.persisted? && params[:version].present? && @draft.lock_version.to_s != params[:version].to_s
      raise ActiveRecord::StaleObjectError.new(@draft, "edit")
    end
    if params[:intent] == "discard"
      @draft.destroy!
      Rails.logger.info "Draft #{@draft.id} discarded by user #{current_user.id}"
      return redirect_to @society, notice: "Draft discarded."
    end

    @event = Event.new(event_params.except(:society_id))
    @event.assign_attributes(society: @society, organizer: current_user, time_zone: browser_timezone || Time.zone.name)
    if @event.start_time && !@event.end_time && @event.presentation&.tasting_minutes
      @event.end_time = @event.start_time + @event.presentation.tasting_minutes.minutes
    end
    member_id = params.dig(:event, :member_host)
    if member_id.present?
      @event.host_id = member_id
    else
      @event.host_name = params.dig(:event, :guest_presenter).to_s.strip.presence
    end
    @lineup = Array(params[:lineup]).map { |value| value.to_s.to_i }.uniq
    unless allowed_plan?
      return render :new, status: :unprocessable_entity
    end
    if @event.presentation && params[:lineup_edited] != "1"
      @lineup = (@event.presentation.presentation_bottles.linked.ordered.pluck(:bottle_id) + @lineup).uniq
    end
    @draft.plan = @draft.plan.slice("first_tasting").merge(event: @event.attributes.slice(*plan_fields), lineup: @lineup)
    @draft.save!
    Rails.logger.info "Draft #{@draft.id} saved by user #{current_user.id} for society #{@society.id}"
    return redirect_to @society, notice: "Draft saved. No invitations sent." if params[:intent] == "draft"
    return render :new, status: :unprocessable_entity unless @event.valid?

    redirect_to new_society_event_path(@society, draft_id: @draft.id, preview: 1), status: :see_other
  rescue ActiveRecord::StaleObjectError
    redirect_to @society, alert: "This draft changed in another tab. Reopen it to see the latest plan."
  end

  def plan_owned_deck
    deck = Presentation.published.find(params[:deck])
    unless current_user.owns_presentation?(deck.id) || deck.included_for?(current_user)
      return redirect_to presentation_path(deck), alert: "Choose a deck in your library."
    end

    draft = current_user.with_lock do
      drafts.for_deck(deck).first || EventDraft.start!(user: current_user, society: @society, deck: deck,
        first: @society.creator_id == current_user.id && !@society.events.exists? &&
          !drafts.where("plan ->> 'first_tasting' = 'true'").exists?)
    end
    redirect_to new_society_event_path(@society, draft_id: draft.id), status: :see_other
  end

  def plan_fields
    %w[title description location start_time end_time time_zone host_id host_name presentation_id
       pours_hidden_until_complete yes_cutoff_hours]
  end

  def allowed_plan?
    if @event.presentation_id && !@event.deck_offerable?(@event.presentation_id, include_current: false)
      @event.errors.add(:base, "Choose an available deck or remove it.")
    end
    if @event.host_id && !@society.society_memberships.exists?(user_id: @event.host_id, status: "active")
      @event.errors.add(:base, "Choose an active member as host.")
    end
    if Bottle.where(id: @lineup).count != @lineup.length
      @event.errors.add(:base, "A bottle is unavailable. Check your lineup before continuing.")
    end
    @event.errors.empty?
  end

  def publish_plan
    @draft = drafts.find(params[:draft_id])
    @draft.with_lock do
      if params[:version].to_s != @draft.lock_version.to_s
        raise ActiveRecord::StaleObjectError.new(@draft, "publish")
      end
      @event = @draft.build_event
      @lineup = @draft.lineup
      return render :new, status: :unprocessable_entity unless @event.valid? && allowed_plan?

      @event.save!
      @event.add_lineup!(@lineup)
      @draft.destroy!
      announce_event
    end
    if @draft.first_tasting?
      redirect_to society_event_path(@society, @event, invite: 1), notice: "Your first tasting is on the calendar."
    else
      redirect_to @event, notice: "Event published."
    end
  end

  def announce_event
    Rails.logger.info "Event #{@event.id} published in society #{@event.society_id} by user #{current_user.id}"
    EventNotificationJob.perform_later(@event.id, "created")
    EventReminderJob.schedule(@event)
  end
end
