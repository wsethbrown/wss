require "test_helper"

class ReviewReadingTest < ActionDispatch::IntegrationTest
  setup do
    @society = societies(:single_malt)
    @event = events(:spring_blind)
    @bottle = bottles(:ardbeg_10)
  end

  test "a repeat tasting replaces a society vote but keeps the previous night intact" do
    newer = events(:mystery_flight)
    newer.update_columns(start_time: 3.days.ago, end_time: 3.days.ago + 2.hours)
    newer.event_bottles.create!(bottle: @bottle, position: 2)
    EventRsvp.new(event: newer, user: users(:john), status: "yes").save!(validate: false)
    reviews(:john_spring_ardbeg).update_columns(created_at: 2.weeks.ago)
    reviews(:seth_spring_ardbeg).update_columns(created_at: 2.weeks.ago)
    @bottle.reviews.create!(event: newer, user: users(:john), rating: 2, notes: "Much sharper this time.")
    ratings = Bottles::Ratings.new(@bottle)
    assert_equal 3, ratings.societies.first.verdict_avg
    assert_equal 4.25, ratings.nights(event: @event).first.night_avg
    assert_equal 3, ratings.societies.first.board_rank

    get verdict_bottle_path(@bottle, society_id: @society.id)
    assert_response :success
    assert_select ".review-entry", count: 2
    assert_includes response.body, "Much sharper this time."
    assert_not_includes response.body, "Smoke first"
    assert_select "a[href=?]", society_event_path(@society, @event, pour: @bottle.id, anchor: "verdict")
    get verdict_bottle_path(@bottle, society_id: @society.id, history: "all")
    assert_select ".review-entry", count: 3
    assert_select ".review-entry", text: /A newer review counts toward the society average.*Smoke first/m
    get review_path(reviews(:seth_spring_ardbeg))
    assert_includes response.body, "This rating counts for #{@society.name}."
    assert_includes response.body, "A newer review by this person counts toward the community average."
  end

  test "rescheduling a blind tasting hides its lineup on every public result" do
    @event.update_columns(pours_hidden_until_complete: true, start_time: 2.days.from_now, end_time: 3.days.from_now)
    assert_empty @society.review_board
    assert_empty @bottle.society_verdicts
    [ bottle_path(@bottle), review_path(reviews(:john_spring_ardbeg)), reviews_path(feed: "nights") ].each do |path|
      get path
      assert_response :success
      assert_not_includes response.body, @event.title
      assert_not_includes response.body, society_event_path(@society, @event)
    end
    get verdict_bottle_path(@bottle, society_id: @society.id)
    assert_response :not_found
  end

  test "ties share rank across the society board, bottle and night" do
    Review.where(event: @event, bottle: bottles(:glendronach_12)).update_all(rating: 4)
    assert_equal [ 1, 2, 2 ], @society.review_board.map(&:board_rank)
    ratings = Bottles::Ratings.new(bottles(:glendronach_12))
    assert_equal 2, ratings.societies.first.board_rank
    assert_equal 2, ratings.nights.first.night_rank
    get society_event_path(@society, @event, pour: @bottle.id)
    assert_select "#verdict h3", text: "Ardbeg 10 that night"
    assert_select "#verdict li b", text: "#2", count: 2
    assert_select "#verdict a[href=?]", review_path(reviews(:john_spring_ardbeg))
  end

  test "the ranking link returns to the right page of a longer board" do
    15.times do |i|
      bottle = Bottle.create!(name: "Flight sample #{i}", distillery: "Example")
      @event.event_bottles.create!(bottle: bottle, position: 4 + i)
      bottle.reviews.create!(user: users(:john), event: @event, rating: 5)
    end
    get verdict_bottle_path(@bottle, society_id: @society.id)
    assert_select "a[href=?]", society_path(@society, board_page: 2, anchor: "board-bottle-#{@bottle.id}"), text: /#16 of 18 bottles/
    get society_path(@society, board_page: 2)
    assert_select "[data-role=board-row]", count: 3
    assert_select "#board-bottle-#{@bottle.id} a[href=?]", verdict_bottle_path(@bottle, society_id: @society.id)
  end

  test "event and outside filters keep the same overall average" do
    %w[events outside].each do |setting|
      get bottle_path(@bottle, setting: setting)
      assert_select ".review-entry", count: 2
      assert_select ".review-origin", count: setting == "events" ? 2 : 0
      assert_select ".rating-primary", text: /#{@bottle.average_rating.to_i}/
    end
  end

  test "the setting picker allows a past pour and rejects an unavailable event" do
    sign_in users(:seth)
    bottle = bottles(:four_roses_sb)
    get new_bottle_review_path(bottle)
    assert_select "#link_event option", count: 2
    assert_select "#link_event option[value=?]", @event.id.to_s
    assert_no_difference "Review.count" do
      post bottle_reviews_path(bottle), params: { link_event: events(:mystery_flight).id, review: { rating: 4.5 } }
      assert_response :unprocessable_entity
    end
    post bottle_reviews_path(bottle), params: { link_event: @event.id, review: { rating: 4.5 } }
    assert_redirected_to review_path(bottle.reviews.find_by!(user: users(:seth), event: @event))
  end

  test "an explicit outside review is never adopted by a recent event" do
    sign_in users(:seth)
    @event.update_columns(start_time: 2.days.ago, end_time: 2.days.ago + 2.hours)
    bottle = bottles(:four_roses_sb)
    post bottle_reviews_path(bottle), params: { link_event: "", review: { rating: 2 } }
    assert_redirected_to review_path(bottle.reviews.find_by!(user: users(:seth), event: nil))
    assert_equal 4, bottle.society_verdicts.first.verdict_avg
  end
end
