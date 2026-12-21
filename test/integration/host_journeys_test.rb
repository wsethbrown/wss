require "test_helper"

class HostJourneysTest < ActionDispatch::IntegrationTest
  setup do
    @host = users(:one)
    @society = Society.create!(creator: @host, name: "Glass Club", is_private: true)
    @deck = Presentation.create!(author: users(:admin), title: "The first flight", content: "Read this", duration: "45 min", price: 15)
    @deck.update_column(:published, true)
    @host.user_presentations.create!(presentation: @deck, purchase_type: "credit", purchased_at: Time.current)
    @bottle = bottles(:lagavulin)
  end

  test "a deck owner can resume one ordered draft and publish with default duration and an event invite" do
    sign_in @host
    @deck.presentation_bottles.create!(bottle: @bottle, position: 2)
    @deck.presentation_bottles.create!(bottle: bottles(:eagle_rare), position: 1)
    @host.shelf_items.create!(bottle: @bottle, position: 1)
    get presentation_path(@deck)
    assert_response :success
    assert_select "#deck-actions", count: 1
    assert_select "#deck-actions button", text: "Plan a tasting"
    assert_select "h1", text: @deck.title
    assert_select "h2", text: /is in your library/, count: 0
    assert_includes response.body, "On your shelf"
    assert_no_difference [ "CreditTransaction.count", "Event.count" ] do
      assert_difference "EventDraft.count", 1 do
        2.times { post society_events_path(@society), params: { deck: @deck.id, intent: "from_deck" } }
      end
    end
    draft = EventDraft.find_by!(user: @host)
    assert_equal [ bottles(:eagle_rare).id, @bottle.id ], draft.lineup
    get dashboard_path
    assert_select "h1", text: @deck.title
    assert_select "a", text: "Resume draft"
    assert_select "#waiting-heading, #next-tastings-heading", count: 0
    get presentation_path(@deck)
    assert_select "a", text: "Resume draft"
    get new_society_event_path(@society, draft_id: draft.id)
    assert_select "[data-event-times-minutes-value='45']"
    start = 5.days.from_now.change(hour: 18)
    post society_events_path(@society), params: { draft_id: draft.id, intent: "preview", version: draft.lock_version,
      event: { title: @deck.title, presentation_id: @deck.id, start_time: start.iso8601 },
      lineup_edited: "1", lineup: [ @bottle.id ] }
    assert_response :redirect
    assert_equal start + 45.minutes, draft.reload.build_event.end_time
    post society_events_path(@society), params: { draft_id: draft.id, version: draft.lock_version, intent: "publish" }
    event = @society.events.sole
    assert_equal [ @bottle.id ], event.event_bottles.pluck(:bottle_id)
    follow_redirect!
    assert_select "textarea[aria-label='Shopping list']", text: @bottle.display_name
    assert_select "input[value=?]", society_invite_url(@society.reload.invite_token, event_id: event.id)
    get dashboard_path
    assert_select "a", text: "Prepare tasting"
    event.update_columns(tasting_finished_at: Time.current)
    get dashboard_path
    assert_select "a[href=?]", new_society_event_path(@society), text: "Plan the next tasting"
    assert_select "a", text: "See results"
  end

  test "a visitor cannot create an event for another group or use a deck they do not own" do
    sign_in users(:john)
    assert_no_difference "EventDraft.count" do
      post society_events_path(@society), params: { deck: @deck.id, intent: "from_deck" }
      post society_events_path(societies(:whiskey_lovers)), params: { deck: @deck.id, intent: "from_deck" }
    end
  end

  test "an event invite carries the destination across sign-in and cannot target another society" do
    event = @society.events.create!(organizer: @host, title: "Private flight", start_time: 4.days.from_now, end_time: 5.days.from_now)
    url = society_invite_path(@society.invite_token!, event_id: event.id)
    get url
    assert_not_includes response.body, event.title
    sign_in users(:seth)
    get dashboard_path
    assert_redirected_to society_event_path(@society, event)
    get url
    assert_redirected_to society_event_path(@society, event)
    get society_invite_path(@society.invite_token, event_id: events(:spring_blind).id)
    assert_redirected_to society_path(@society)
    sign_out users(:seth)
    sign_in users(:jane)
    get url
    assert_select "form[action=?]", url
    post url
    assert_redirected_to society_event_path(@society, event)
  end

  test "a match must be confirmed by an admin and an old form cannot change an already linked pour" do
    pour = @deck.presentation_bottles.create!(name: @bottle.name)
    attrs = { original: pour.name, version: pour.updated_at.iso8601(6), decision: "link", bottle_id: @bottle.id }
    sign_in @host
    patch admin_pour_match_path(pour), params: attrs
    assert_nil pour.reload.bottle_id
    sign_in users(:admin)
    get admin_pour_matches_path
    assert_response :success
    assert_select "input[value=?]", @bottle.id.to_s
    patch admin_pour_match_path(pour), params: attrs
    assert_equal @bottle, pour.reload.bottle
    patch admin_pour_match_path(pour), params: attrs.merge(bottle_id: bottles(:eagle_rare).id)
    assert_equal @bottle, pour.reload.bottle
  end
end
