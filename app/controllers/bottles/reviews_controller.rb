# Creating a review in the context of a bottle (solo tastings, Phase 1).
# Event-tagged creation arrives in Phase 2 via the event page.
class Bottles::ReviewsController < ApplicationController
  before_action :authenticate_user!
  before_action :set_bottle

  def new
    @review = @bottle.reviews.new
  end

  def create
    @review = @bottle.reviews.new(review_params)
    @review.user = current_user
    # Only attach the night shown when the form was opened.
    if !params.key?(:link_event) || params[:link_event] == @recent_event&.id.to_s
      @review.event = @recent_event
    end

    if @review.save
      notice = if @review.event
        "Your tasting is on the record and linked to #{@review.event.title}."
      else
        "Your tasting is on the record."
      end
      redirect_to review_path(@review), notice: notice
    else
      render :new, status: :unprocessable_entity
    end
  end

  private

  def set_bottle
    @bottle = Bottle.find_by!(slug: params[:bottle_id])
    @recent_event = recent_attended_event_for(@bottle)
  end

  # The most recent event, ended within the last 7 days, that the reviewer
  # attended (RSVP yes) and that poured this bottle. Past events are always
  # revealed, so the secret-pours gate is satisfied by construction. Skips
  # events the user already reviewed this bottle at (one review per context).
  def recent_attended_event_for(bottle)
    Event.joins(:event_bottles, :event_rsvps)
         .where(event_bottles: { bottle_id: bottle.id })
         .where(event_rsvps: { user_id: current_user.id, status: "yes" })
         .where(current_pour_id: nil)
         .where(end_time: 7.days.ago..Time.current)
         .order(end_time: :desc)
         .detect { |event| !current_user.reviews.exists?(bottle: bottle, event: event) }
  end

  def review_params
    params.require(:review).permit(:rating, :notes, :nose, :palate, :finish, :body_notes, :price_paid, flavor_wheel: Review::DESCRIPTOR_LEXICON.keys, images: [])
  end
end
