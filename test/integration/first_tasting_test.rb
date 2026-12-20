require "test_helper"

class FirstTastingTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @user.update!(subscription_status: "active", subscription_plan: "monthly", subscription_ends_at: 1.month.from_now)
    @deck = Presentation.create!(title: "Bourbon Basics", price: 16.99, author: users(:admin), content: "A night in Kentucky")
    @deck.update_column(:published, true)
    sign_in @user
  end

  test "return, private society, deliberate redemption, saved schedule, preview and invite" do
    CreditTransaction.grant_welcome_credit(@user)
    get account_path(subscription: "success", setup: "first", deck: @deck.id)
    assert_redirected_to first_tasting_path(deck: @deck.id)
    follow_redirect!
    assert_select "input[name='society[is_private]'][checked][value=true]"
    assert_select "input[name=deck][value=?]", @deck.id.to_s
    society = create_society
    assert_no_difference "Society.count" do
      post first_tasting_path, params: { society: { name: "Double click" } }
    end
    get first_tasting_path(deck: @deck.id)
    assert_select "button", text: /Use 1 credit/
    assert_equal 1, @user.reload.credits
    assert_difference "EventDraft.count", 1 do
      2.times { choose(society, "credit") }
    end
    assert_equal 0, @user.reload.credits
    assert @user.owns_presentation?(@deck.id)
    draft = EventDraft.find_by!(user: @user)
    get dashboard_path
    assert_select "a[href=?]", first_tasting_path
    get first_tasting_path
    assert_redirected_to new_society_event_path(society, draft_id: draft.id)
    follow_redirect!
    assert_select "h1", text: "Set a date"
    assert_select "option[selected][value=?]", @deck.id.to_s
    start = 7.days.from_now.change(hour: 18)
    post society_events_path(society), params: { draft_id: draft.id, intent: "preview", version: draft.lock_version,
      event: { title: @deck.title, presentation_id: @deck.id, start_time: start.iso8601, end_time: (start + 2.hours).iso8601 } }
    follow_redirect!
    assert_select "article p", text: @deck.title, count: 0
    assert_select "button", text: "Publish event"
    assert_no_difference "CreditTransaction.count" do
      assert_difference "Event.count", 1 do
        post society_events_path(society), params: { draft_id: draft.id, intent: "publish", version: draft.reload.lock_version }
      end
    end
    event = society.events.sole
    assert_equal @deck, event.presentation
    assert_redirected_to society_event_path(society, event, invite: 1)
    follow_redirect!
    assert_operator response.body.index("Invite your friends"), :<, response.body.index("Your RSVP")
    assert_select "input[aria-label='Society invite link'][value=?]", society_invite_url(society.reload.invite_token, event_id: event.id)
    get dashboard_path
    assert_select "a[href=?]", first_tasting_path, count: 0
    assert_no_difference [ "EventDraft.count", "CreditTransaction.count" ] do
      choose(society, "credit")
      assert_redirected_to dashboard_path
    end
    society.update!(is_private: false)
    sign_out @user
    get society_event_path(society, event, invite: 1)
    assert_response :success
    assert_not_includes response.body, society.invite_token
  end

  test "an ownership conflict rolls back the debit inside first tasting setup" do
    CreditTransaction.grant_welcome_credit(@user)
    society = create_society
    UserPresentation.any_instance.stubs(:save!).raises(ActiveRecord::RecordNotUnique)
    assert_no_difference [ "EventDraft.count", "CreditTransaction.count", "UserPresentation.count" ] do
      choose(society, "credit")
    end
    assert_equal 1, @user.reload.credits
  end

  test "hosts can claim a free deck without a balance" do
    @deck.update_column(:price, 0)
    society = create_society
    follow_redirect!
    assert_select "button", text: "Use this deck at no cost"
    assert_no_difference "CreditTransaction.count" do
      choose(society, "available")
    end
    assert @user.owns_presentation?(@deck.id)
    assert_equal @deck, EventDraft.find_by!(user: @user).build_event.presentation
  end

  test "pending payment or a forged return cannot create a society or spend credits" do
    @user.update!(subscription_status: nil)
    get account_path(subscription: "success", setup: "first")
    follow_redirect!
    assert_select "h1", text: /Waiting/
    assert_no_difference [ "Society.count", "CreditTransaction.count", "EventDraft.count" ] do
      post first_tasting_path, params: { society: { name: "Attempt" } }
      choose(societies(:bourbon_club), "credit")
    end
  end

  test "society only hosts can choose a blind tasting without credits" do
    @user.update!(subscription_plan: "founding_society")
    @deck.update_columns(included_with_membership: true, tasting_guide: "a-story-someone-else-wrote")
    society = create_society
    follow_redirect!
    assert_select "button", text: "Use this deck at no cost"
    assert_no_difference [ "CreditTransaction.count", "UserPresentation.count" ] do
      choose(society, "available")
    end
    draft = EventDraft.find_by!(user: @user)
    assert_equal @deck, draft.build_event.presentation
    assert draft.build_event.pours_hidden_until_complete?
  end

  test "no credits, mismatched society, and a deckless tasting" do
    society = create_society
    assert_no_difference "EventDraft.count" do
      choose(societies(:bourbon_club), "credit")
      choose(society, "credit")
    end
    choose(society, "own")
    assert_nil EventDraft.find_by!(user: @user).build_event.presentation
  end

  test "sign in carries the deck and billing choice to the matching plan" do
    sign_out @user
    get membership_path(deck: @deck.id)
    assert_select "a[href=?]", auth_path(return_to: membership_path(deck: @deck.id, plan: "yearly", anchor: "plan-yearly"))
    assert_select "a[href=?]", auth_path(return_to: membership_path(deck: @deck.id, plan: "founding_monthly", anchor: "founding_monthly"))
  end

  private

  def create_society
    post first_tasting_path, params: { society: { name: "Friday Club" }, deck: @deck.id }
    assert_redirected_to first_tasting_path(deck: @deck.id)
    @user.societies.sole.tap { |society| assert society.private? }
  end

  def choose(society, choice)
    post choose_first_tasting_path, params: { society_id: society.id, deck: @deck.id, choice: choice }
  end
end
