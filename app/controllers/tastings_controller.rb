class TastingsController < ApplicationController
  before_action :authenticate_user!
  before_action :load_night
  after_action :verify_authorized
  rescue_from TastingSession::Conflict, ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique do |error|
    Rails.logger.warn "Tasting #{@event.id} refused #{action_name}: #{error.class}"
    redirect_to tasting_event_path(@event), alert: error.is_a?(ActiveRecord::RecordNotUnique) ? "Score already saved." : error.message, status: :see_other
  end

  def show
    authorize @event, :show?
    @manager = policy(@event).manage_pours?
    @going = @event.event_rsvps.yes.exists?(user: current_user)
    response.headers["Cache-Control"] = "no-store"
    if @going && @event.awaiting_tasting?
      @state = [ nil, false, 0 ]
      return render json: @state if request.format.json?
      return render :waiting
    end
    unless @event.live? && (@going || @manager)
      return render json: [ nil, true, 0 ] if request.format.json?
      return redirect_to @event
    end

    @pours = @event.event_bottles.ordered.includes(:bottle).to_a
    @pour = @pours.find { |row| row.id == @event.current_pour_id }
    @number = @pours.index(@pour) + 1
    @mine = @pour.tasting_scores.find_by(user: current_user)
    @votes = @pour.tasting_scores.count
    @state = [ @pour.id, @pour.revealed_at?, @votes ]
    respond_to do |format|
      format.html
      format.json { render json: @state }
    end
  end

  def update
    authorize @event, :manage_pours?
    @session.change!(params[:command], params[:pour_id])
    redirect_to @event.live? ? tasting_event_path(@event) : event_path(@event, anchor: "verdict"), status: :see_other
  end

  def score
    authorize @event, :show?
    @session.score!(params[:pour_id], params[:rating], params[:notes])
    redirect_to tasting_event_path(@event), notice: "Score saved.", status: :see_other
  end

  private

  def load_night
    @event = Event.find(params[:id])
    @session = TastingSession.new(@event, current_user)
  end
end
