# Serialize host transitions and guest submissions on the event. A stale
# browser must never write a score against the next glass.
class TastingSession
  class Conflict < StandardError; end

  def initialize(event, user)
    @event = event
    @user = user
  end

  def change!(command, expected_id)
    @event.with_lock do
      if command == "start"
        raise Conflict, "This tasting has already started." if @event.live? || @event.tasting_finished_at?
        raise Conflict, "This event has ended." if @event.end_time.past?
        raise Conflict, "You can start the tasting from an hour before the event." unless @event.tasting_start_open?
        first = @event.event_bottles.ordered.first
        raise Conflict, "Add a pour first." unless first
        @event.update!(current_pour_id: first.id)
      else
        pour = current!(expected_id)
        case command
        when "reveal"
          pour.update!(revealed_at: Time.current)
        when "next"
          following = @event.event_bottles.ordered.where("position > ?", pour.position).first
          raise Conflict, "That was the last pour." unless following
          @event.update!(current_pour_id: following.id)
        when "finish"
          finish!
        else
          raise Conflict, "Unknown tasting action."
        end
      end
      Rails.logger.info "Tasting #{@event.id} #{command} by user #{@user.id}"
    end
  end

  def score!(expected_id, rating, notes)
    @event.with_lock do
      pour = current!(expected_id)
      raise Conflict, "Voting for this pour has closed." if pour.revealed_at?
      raise Conflict, "Only guests marked going can rate." unless @event.event_rsvps.yes.exists?(user: @user)
      score = pour.tasting_scores.find_or_initialize_by(user: @user)
      score.update!(rating: rating, notes: notes)
      Rails.logger.info "Tasting score #{score.id} saved for pour #{pour.id}"
    end
  end

  private

  def current!(expected_id)
    unless @event.live? && @event.current_pour_id.to_s == expected_id.to_s
      raise Conflict, "The host changed pours. Check the current glass before rating."
    end
    @event.event_bottles.find(@event.current_pour_id)
  end

  def finish!
    @event.update!(current_pour_id: nil, pours_hidden_until_complete: false, tasting_finished_at: Time.current)
    @event.event_bottles.includes(:tasting_scores).each do |pour|
      pour.tasting_scores.each do |score|
        # A guest may have reviewed this pour before the host started: the
        # live score replaces that rating and keeps their words unless they
        # wrote new ones.
        review = @event.reviews.find_or_initialize_by(user_id: score.user_id, bottle_id: pour.bottle_id)
        merged = review.persisted?
        review.rating = score.rating
        review.notes = score.notes if score.notes.present? || !merged
        review.save!
        Rails.logger.info "Tasting #{@event.id}: live score by user #{score.user_id} updated review #{review.id}" if merged
        score.destroy!
      end
    end
  end
end
