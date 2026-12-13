require "test_helper"

class ClubNightTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @owner = users(:admin)
    @guest = users(:john)
    @club = societies(:single_malt)
    @night = events(:mystery_flight)
    @pour = @night.event_bottles.first
    sign_in @owner
  end

  test "an incomplete plan stays private and publishing the preview announces once" do
    path = society_events_path(@club)
    attrs = { title: "Friday night", society_id: @club.id }
    assert_no_enqueued_jobs only: EventNotificationJob do
      assert_no_difference "Event.count" do
        post path, params: { event: attrs, intent: "draft" }
        draft = EventDraft.last
        get new_society_event_path(@club, draft_id: draft.id)
        assert_select "#event_title[value='Friday night']"
        post path, params: { event: attrs.merge(start_time: 5.days.from_now, end_time: 5.days.from_now + 2.hours),
                             draft_id: draft.id, intent: "preview", lineup: [ @pour.bottle_id ] }
        assert_response :see_other
        follow_redirect!
        assert_response :success
        assert_select "button", text: /Publish/
      end
    end
    draft = EventDraft.last
    sign_in @guest
    get new_society_event_path(@club, draft_id: draft.id)
    assert_not response.body.include?("Friday night")
    sign_in @owner
    assert_enqueued_jobs 1, only: EventNotificationJob do
      post path, params: { draft_id: draft.id, version: draft.lock_version, intent: "publish" }
    end
    assert_equal [ @pour.bottle_id ], Event.find_by!(title: "Friday night").event_bottles.pluck(:bottle_id)
    assert_not EventDraft.exists?(draft.id)
    assert_no_difference "Event.count" do
      post path, params: { draft_id: draft.id, version: draft.lock_version, intent: "publish" }
    end
  end

  test "an attached deck seeds linked pours" do
    deck = Presentation.create!(author: @owner, title: "Island night", content: "x", price: 5)
    deck.update_column(:published, true)
    deck.presentation_bottles.create!(bottle: @pour.bottle)
    patch assign_deck_society_event_path(@club, @night), params: { presentation_id: deck.id }
    assert_equal 1, @night.event_bottles.count
    deck.presentation_bottles.create!(bottle: bottles(:ardbeg_10))
    patch assign_deck_society_event_path(@club, @night), params: { presentation_id: deck.id }
    assert_equal 2, @night.event_bottles.count
  end

  test "joining and declining both refresh per-pour actions" do
    @night.update!(pours_hidden_until_complete: false, start_time: 3.days.from_now, end_time: 3.days.from_now + 2.hours)
    sign_in @guest
    %w[yes no].each do |answer|
      post event_event_rsvps_path(@night), params: { status: answer }, as: :turbo_stream
      assert_response :success
      assert_includes response.body, "pour-action-#{@pour.id}"
      assert_equal answer == "yes", response.body.include?("Join tasting")
    end
  end

  test "live blind scores stay out of the catalog until finish and stale actions fail" do
    @night.event_rsvps.find_or_create_by!(user: @guest) { |r| r.status = "yes" }.update!(status: "yes")
    path = tasting_event_path(@night)
    sign_in @guest
    get path
    assert_match "Waiting for the first pour", response.body
    assert_no_match @pour.bottle.name, response.body
    sign_in @owner
    patch path, params: { command: "start" }
    assert_equal @pour.id, @night.reload.current_pour_id
    sign_in @guest
    get path
    assert_response :success
    assert_no_match @pour.bottle.name, response.body
    assert_select "[data-star-rating-target=star]", count: 5
    assert_select "button[data-value]", count: 10
    assert_select "input[type=hidden][name=rating]"
    assert_no_difference "Review.count" do
      post score_event_path(@night), params: { pour_id: @pour.id, rating: 4.5, notes: "Pear" }
      assert_equal 1, @pour.tasting_scores.count
      post score_event_path(@night), params: { pour_id: -1, rating: 1 }
      assert_equal 4.5, @pour.tasting_scores.first.rating
      patch path, params: { command: "finish", pour_id: @pour.id }
      assert @night.reload.live?
    end
    sign_in @owner
    patch path, params: { command: "reveal", pour_id: @pour.id }
    sign_in @guest
    get path
    assert_match @pour.bottle.name, response.body
    sign_in @owner
    assert_difference "Review.count", 1 do
      patch path, params: { command: "finish", pour_id: @pour.id }
    end
    assert_not @night.reload.live?
    assert_not @club.upcoming_events.exists?(@night.id)
    assert @club.past_events.exists?(@night.id)
    assert_equal "Pear", @night.reviews.find_by!(user: @guest).notes
    assert_empty @pour.tasting_scores.reload
  end

  test "a changed query never adds the old bottle" do
    assert_no_difference "EventBottle.count" do
      post event_event_bottles_path(@night), params: { event_bottle: { bottle_id: bottles(:ardbeg_10).id, query: "Lagavulin" } }
    end
    assert_match /Pick a bottle/, flash[:alert]
  end

  test "cataloging during a solo review opens the rating form" do
    post bottles_path, params: { bottle: { name: "Elm Street Single Malt", distillery: "Elm Street" }, review: "1" }
    assert_redirected_to new_bottle_review_path(Bottle.find_by!(name: "Elm Street Single Malt"))
  end

  test "the deadline follows the plan and scoring starts with the tasting" do
    @night.update!(yes_cutoff_hours: 12, start_time: 15.hours.from_now, end_time: 18.hours.from_now, pours_hidden_until_complete: false)
    assert_not @night.new_yes_closed?
    assert_not @night.scoring_open?
    @night.event_rsvps.find_or_create_by!(user: @guest) { |r| r.status = "yes" }.update!(status: "yes")
    @night.add_lineup!([ bottles(:ardbeg_10).id ])
    sign_in @guest
    travel 4.hours
    assert @night.new_yes_closed?
    attrs = { bottle_id: @pour.bottle.to_param, advance: "1", review: { rating: "4.5" } }
    assert_no_difference "Review.count" do
      post event_reviews_path(@night), params: attrs
    end
    travel 12.hours
    post event_reviews_path(@night), params: attrs
    assert_redirected_to new_event_review_path(@night, bottle_id: bottles(:ardbeg_10))
    follow_redirect!
    assert_match "1 of 2 reviewed", response.body
  end
end
