class PresentationsController < ApplicationController
  include ActivityLogger
  include DesignPreview
  before_action :set_guide_preview, only: [ :index, :show ]

  before_action :set_presentation, only: [ :show, :present ]

  def index
    # The library is fully empty only when there are no published decks at all,
    # distinct from "your filters matched nothing".
    @library_empty = Presentation.published.none?

    # Filter options come from the catalog itself, so a new category shows up
    # automatically and an empty one never renders a dead filter.
    @categories = Presentation.published.where.not(category: [ nil, "" ])
                              .distinct.order(:category).pluck(:category)
    @difficulties = %w[Beginner Intermediate Advanced] &
                    Presentation.published.distinct.pluck(:difficulty).compact

    @presentations = DeckCatalog.new(Presentation.published, params, current_user).results
                                .includes(:author).preload(:presentation_bottles)
    @presentations = case params[:sort]
    when "newest"     then @presentations.recent
    when "price_low"  then @presentations.order(:price)
    when "price_high" then @presentations.order(price: :desc)
    when "popular"    then @presentations.popular
    when "fewest"
      @presentations.order(Arel.sql("(SELECT NULLIF(COUNT(*), 0) FROM presentation_bottles WHERE presentation_id = presentations.id) ASC NULLS LAST"), :title)
    else
      # Keep editor features first. Give the next places to contrasting formats.
      @presentations.order(featured: :desc).in_order_of(:tasting_guide, %w[bourbon-basics mint-julep a-story-someone-else-wrote], filter: false).popular
    end

    @presentations = @presentations.page(params[:page]).per(12)
  end

  def show
    # Page views are deliberately not logged: one ActivityLog row (with IP+UA)
    # per authenticated view was over half the table and nothing consumed it.

    # Returning from Stripe Checkout: verify and grant here, then redirect to
    # the clean URL so the message is a real flash (one showing, gone on
    # refresh) instead of a banner the query string keeps resurrecting.
    return if handle_checkout_return

    # Full access unlocks the presenter and downloads. The detail page
    # keeps the same short preview for buyers and hosts.
    # The visibility check above still uses the real account. Only the deck
    # switches to a guest view. Never change Devise or the admin's session.
    @buyer_preview = current_user&.admin? && params[:preview] == "buyer"
    @deck_viewer = current_user unless @buyer_preview
    @full_story = @presentation.can_download_full_presentation?(@deck_viewer)

    if @full_story && @presentation.published? &&
       (@deck_viewer.owns_presentation?(@presentation.id) || @presentation.included_for?(@deck_viewer))
      @host_societies = @deck_viewer.hosting_societies.order(:name).to_a
      @host_draft = EventDraft.where(user: @deck_viewer, society: @host_societies).for_deck(@presentation)
        .includes(:society).order(updated_at: :desc).first
      @planned_event = Event.upcoming.where(organizer: @deck_viewer, presentation: @presentation, society: @host_societies).first
    end
    @shelf_ids = @deck_viewer ? @deck_viewer.shelf_items.pluck(:bottle_id).compact.to_set : Set.new
    @guide_key = @presentation.tasting_guide.presence
    if @guide_preview && !@guide_key
      @guide_key = TastingGuide.sample_key(@presentation.title)
      @guide_sample = TastingGuide::SAMPLES[@guide_key]
    end
    @guide = TastingGuide::EDITIONS[@guide_key]

    @more_decks = Presentation.published.where.not(id: @presentation.id).recent.limit(3)
  end

  # Full-screen in-browser slide player, the tasting venue. Owners/admins only.
  def present
    unless user_signed_in? && @presentation.can_download_full_presentation?(current_user) &&
           @presentation.slide_images.attached?
      redirect_to presentation_path(@presentation) and return
    end
    render layout: false
  end

  private

  # Stripe sends the buyer back with ?purchase=success&session_id=... We
  # confirm the payment with Stripe and grant access on the spot (the webhook
  # stays the backstop, and both are idempotent). Returns true when it has
  # redirected. Never trusts the query string alone: the old banner claimed
  # "you now have access" on any URL carrying purchase=success.
  def handle_checkout_return
    return false if params[:purchase].blank?

    if params[:purchase] == "cancelled"
      redirect_to presentation_path(@presentation), alert: "Purchase cancelled. You can try again any time." and return true
    end
    return false unless params[:purchase] == "success"

    unless user_signed_in?
      redirect_to presentation_path(@presentation) and return true
    end

    if params[:session_id].present? && !@presentation.purchased_by?(current_user)
      begin
        session = Stripe::Checkout::Session.retrieve(params[:session_id])
        Presentations::CheckoutFulfillment.fulfill!(session, expected_user: current_user)
      rescue Stripe::StripeError => e
        Rails.logger.error "Checkout return for presentation #{@presentation.id}, user #{current_user.id}: Stripe lookup failed: #{e.message}"
      end
    end

    if @presentation.reload.purchased_by?(current_user)
      Rails.logger.info "Checkout return: user #{current_user.id} confirmed owning presentation #{@presentation.id}"
      redirect_to presentation_path(@presentation), notice: "Purchase complete. #{@presentation.title} is yours." and return true
    end

    # Paid but not yet granted: the webhook is still the safety net, so say
    # something true rather than promising access we can't see.
    Rails.logger.warn "Checkout return: user #{current_user.id} has no purchase row yet for presentation #{@presentation.id}; webhook pending"
    redirect_to presentation_path(@presentation),
                alert: "Payment received. Your deck is still unlocking, refresh in a moment and it will be here." and return true
  end

  def set_guide_preview
    @guide_preview = params[:design] == "next" && design_preview_allowed?
  end

  def set_presentation
    @presentation = Presentation.find(params[:id])
    ensure_deck_visible!
  end

  # An unpublished deck 404s as if it didn't exist (no existence leak), except
  # to admins (with a draft banner) and to people who own it with working
  # access: unpublishing hides a deck from the library, never from its owners.
  def ensure_deck_visible!
    return if @presentation.visible_to?(current_user)

    Rails.logger.info "Unpublished presentation #{@presentation.id} refused for #{current_user ? "user #{current_user.id}" : 'a signed-out visitor'}: no access"
    raise ActiveRecord::RecordNotFound
  end
end
