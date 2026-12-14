# A first night becomes an ordinary EventDraft as soon as the host confirms
# the deck. Returning from another device picks up the same draft.
class FirstTastingsController < ApplicationController
  before_action :authenticate_user!
  before_action :require_membership

  def show
    @society = first_society
    @suggestion = Presentation.published.find_by(id: deck_id) if deck_id
    unless @society
      @society = Society.new(is_private: true)
      authorize @society, :create?
      return render :society
    end

    authorize Event.new(society: @society), :create?
    if (draft = first_draft)
      return redirect_to new_society_event_path(@society, draft_id: draft.id)
    end

    return redirect_to dashboard_path if current_user.hosted_tasting?

    @owned = current_user.user_presentations.pluck(:presentation_id).to_set
    usable = Presentation.published
    unless current_user.credits.to_i.positive?
      usable = usable.where(id: @owned.to_a).or(usable.where(included_with_membership: true)).or(usable.free)
    end
    @decks = DeckCatalog.new(usable, params, current_user).results.preload(:presentation_bottles)
                        .with_attached_slide_images.with_attached_featured_image.order(:title).to_a
    @selected = @decks.find { |deck| deck.id == @suggestion&.id } ||
      @decks.find { |deck| deck.title == "Bourbon Basics" } || @decks.first
  end

  def create
    current_user.with_lock do
      @society = first_society
      unless @society
        @society = current_user.societies.build(params.require(:society).permit(:name, :is_private))
        @society.is_private = true unless params[:society].key?(:is_private)
        authorize @society, :create?
        @society.save
      end
    end
    if @society.persisted?
      redirect_to first_tasting_path(deck: deck_id), status: :see_other
    else
      @suggestion = Presentation.published.find_by(id: deck_id) if deck_id
      render :society, status: :unprocessable_entity
    end
  end

  def choose
    current_user.with_lock do
      @society = first_society
      unless @society && @society.id.to_s == params[:society_id].to_s && current_user.has_active_subscription?
        return redirect_to first_tasting_path, alert: "Check your society before choosing a deck."
      end
      authorize Event.new(society: @society), :create?
      @draft = first_draft
      unless @draft
        return redirect_to dashboard_path if current_user.hosted_tasting?

        deck = Presentation.published.find_by!(id: deck_id) unless params[:choice] == "own"
        if deck && !current_user.can_access_presentation?(deck.id)
          if deck.free?
            current_user.user_presentations.create!(presentation: deck, purchase_type: "direct",
              purchase_price: 0, purchased_at: Time.current)
            log_activity(:presentation_purchased, deck, { purchase_type: "free", price: 0 })
          elsif params[:choice] == "credit" && CreditTransaction.use_credit(current_user, deck)
            log_activity(:presentation_purchased, deck, { purchase_type: "credit", price: 1 })
            log_activity(:credits_used, deck, { amount: 1 })
          else
            return redirect_to first_tasting_path(deck: deck.id), alert: "Check your credit balance and choose an available deck."
          end
        end
        @draft = EventDraft.create!(user: current_user, society: @society, plan: {
          first_tasting: true,
          event: { title: deck&.title || "Our first tasting", presentation_id: deck&.id,
                   pours_hidden_until_complete: deck&.guide&.mode == :blind },
          lineup: deck ? deck.presentation_bottles.linked.ordered.pluck(:bottle_id).uniq : []
        })
      end
    end
    redirect_to new_society_event_path(@society, draft_id: @draft.id), status: :see_other
  rescue ActiveRecord::RecordNotUnique
    redirect_to first_tasting_path(deck: deck_id), alert: "Your library changed. Check your selection and try again."
  end

  private

  def first_society
    current_user.societies.order(:id).first
  end

  def first_draft
    EventDraft.where(user: current_user, society: @society).find_by("plan ->> 'first_tasting' = 'true'")
  end

  def deck_id
    params[:deck] if params[:deck].to_s.match?(/\A[0-9]{1,18}\z/)
  end

  def require_membership
    return if current_user.has_active_subscription?

    render :pending
  end
end
