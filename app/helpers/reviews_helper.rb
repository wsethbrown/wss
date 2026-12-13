module ReviewsHelper
  def review_setting(review)
    return "Outside an event" unless review.event
    return "A private society event" if review.event.society.private?

    "At a society event"
  end

  def board_bottle_path_for(society, bottle)
    page = (society.board_position - 1) / Bottles::Ratings::BOARD_SIZE + 1
    society_path(society, board_page: (page if page > 1), anchor: "board-bottle-#{bottle.id}")
  end

  def pour_results_path(event, bottle)
    society_event_path(event.society, event, pour: bottle.id, anchor: "verdict")
  end
end
