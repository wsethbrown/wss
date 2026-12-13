module Bottles
  # Rank the complete field before selecting a bottle or paginating a board.
  # RANK shares places on ties. ROW_NUMBER locates the exact board page.
  class Ratings
    BOARD_SIZE = 15

    def self.board(society)
      rows = society_scores(society.id)
      Bottle.joins("INNER JOIN (#{rows.to_sql}) scores ON scores.bottle_id = bottles.id")
            .select("bottles.*, scores.*").order("scores.board_position")
    end

    def self.society_scores(society_ids)
      latest = Review.at_revealed_events.where(events: { society_id: society_ids })
                     .select("DISTINCT ON (events.society_id, reviews.bottle_id, reviews.user_id)
                              events.society_id, reviews.bottle_id, reviews.rating")
                     .order("events.society_id, reviews.bottle_id, reviews.user_id, reviews.created_at DESC, reviews.id DESC")
      Review.from(latest, :ratings).joins("INNER JOIN bottles ON bottles.id = ratings.bottle_id")
            .group("ratings.society_id, ratings.bottle_id, bottles.name").select(<<~SQL)
              ratings.society_id, ratings.bottle_id, AVG(ratings.rating) AS board_avg, COUNT(*) AS board_reviewers,
              RANK() OVER (PARTITION BY ratings.society_id ORDER BY AVG(ratings.rating) DESC) AS board_rank,
              COUNT(*) OVER (PARTITION BY ratings.society_id) AS board_size,
              ROW_NUMBER() OVER (PARTITION BY ratings.society_id ORDER BY AVG(ratings.rating) DESC, bottles.name, ratings.bottle_id) AS board_position
            SQL
    end

    def initialize(bottle)
      @bottle = bottle
    end

    def societies
      ids = Review.from_tasting_nights.where(bottle_id: @bottle.id).select("events.society_id")
      rows = self.class.society_scores(ids)
      Society.public_societies.joins("INNER JOIN (#{rows.to_sql}) scores ON scores.society_id = societies.id")
             .where("scores.bottle_id = ?", @bottle.id)
             .select("societies.*, scores.board_avg AS verdict_avg, scores.board_reviewers AS verdict_reviewers,
                      scores.board_rank, scores.board_size, scores.board_position")
             .order("scores.board_reviewers DESC, societies.name ASC")
    end

    def nights(society: nil, event: nil)
      events = Event.joins(:society).merge(Society.public_societies)
                    .where(id: @bottle.reviews.select(:event_id))
                    .with_revealed_pours
      events = events.where(society: society) if society
      events = events.where(id: event) if event
      scores = Review.where(event_id: events.select(:id)).group(:event_id, :bottle_id).select(<<~SQL)
        event_id, bottle_id, AVG(rating) AS night_avg, COUNT(*) AS night_reviewers,
        RANK() OVER (PARTITION BY event_id ORDER BY AVG(rating) DESC) AS night_rank,
        COUNT(*) OVER (PARTITION BY event_id) AS night_size
      SQL
      Event.joins("INNER JOIN (#{scores.to_sql}) scores ON scores.event_id = events.id")
           .where("scores.bottle_id = ?", @bottle.id).select("events.*, scores.*")
           .preload(:society).order(start_time: :desc, id: :desc)
    end

    # The same stable tiebreak as the boards, including two reviews submitted
    # at the same time. Each event still retains its own results.
    def current_ids(society: nil)
      records = @bottle.reviews
      records = records.at_revealed_events.where(events: { society_id: society.id }) if society
      records.select("DISTINCT ON (reviews.user_id) reviews.id")
             .order("reviews.user_id, reviews.created_at DESC, reviews.id DESC")
    end
  end
end
