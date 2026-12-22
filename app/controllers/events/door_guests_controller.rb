# Guests at the door (issue #88): once answers have closed, the host or an
# event manager marks a society member going so they can score in tasting
# mode and review the pours afterwards.
class Events::DoorGuestsController < ApplicationController
  before_action :authenticate_user!
  after_action :verify_authorized

  def create
    @event = Event.find(params[:id])
    authorize @event, :add_guest?

    unless @event.door_open?
      Rails.logger.warn "Event #{@event.id}: door guest by user #{current_user.id} refused: answers are still open"
      return redirect_to @event, alert: "Guests can still answer for themselves until the event starts."
    end

    guest = @event.door_candidates.find_by(id: params[:user_id])
    unless guest
      Rails.logger.warn "Event #{@event.id}: door guest by user #{current_user.id} refused: user #{params[:user_id].to_i} is not a member to add"
      return redirect_to @event, alert: "Pick a member of this society who is not marked going yet."
    end

    @event.add_at_door!(guest)
    Rails.logger.info "Event #{@event.id}: user #{guest.id} marked going at the door by user #{current_user.id}"
    redirect_to @event, notice: "#{guest.full_name} is marked going."
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique => e
    Rails.logger.error "Event #{@event.id}: door guest by user #{current_user.id} failed: #{e.class}: #{e.message}"
    redirect_to @event, alert: "That guest could not be added. Try again."
  end
end
