class Bottles::ReviewsController < ApplicationController
  before_action :authenticate_user!
  before_action :set_bottle

  def new
    return redirect_to edit_review_path(@outside_review) if @outside_review && @eligible_events.empty?

    @review = @bottle.reviews.new
  end

  def create
    @review = @bottle.reviews.new(review_params)
    @review.user = current_user
    if !params.key?(:link_event)
      # Preserve the seven-day default for clients predating the setting picker.
      @review.event = @eligible_events.select { |night| (7.days.ago..Time.current).cover?(night.end_time) }.max_by(&:end_time)
    elsif params[:link_event].present?
      @review.event = @eligible_events.find { |night| night.id.to_s == params[:link_event] }
      unless @review.event
        @review.errors.add(:base, "That tasting is unavailable. Check the setting before posting.")
        return render :new, status: :unprocessable_entity
      end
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
    @eligible_events = @bottle.review_events_for(current_user)
    @outside_review = @bottle.reviews.find_by(user: current_user, event_id: nil)
  end

  def review_params
    params.require(:review).permit(:rating, :notes, :nose, :palate, :finish, :body_notes, :price_paid, flavor_wheel: Review::DESCRIPTOR_LEXICON.keys, images: [])
  end
end
