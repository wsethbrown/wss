require "test_helper"

class Presentations::PurchasesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:john)
    @deck = Presentation.create!(author: users(:admin), title: "Purchase Deck", content: "Story.", price: 15)
    @deck.update_column(:published, true)
    sign_in @user
  end

  def own(type)
    UserPresentation.create!(user: @user, presentation: @deck, purchase_type: type, purchased_at: Time.current)
  end

  test "double-submitting the credit unlock spends one credit" do
    @user.update!(subscription_status: "active", subscription_ends_at: 1.month.from_now)
    CreditTransaction.record!(user: @user, amount: 2, transaction_type: "granted")

    post presentation_purchases_path(@deck), params: { purchase_method: "credit" }
    post presentation_purchases_path(@deck), params: { purchase_method: "credit" }

    assert_equal 1, UserPresentation.where(user: @user, presentation: @deck).count
    assert_equal 1, @user.reload.credits
    assert_equal CreditTransaction.balance_for(@user), @user.credits
  end

  test "a direct owner is sent back to the deck" do
    own("direct")
    get new_presentation_purchase_path(@deck)
    assert_redirected_to presentation_path(@deck)
  end

  test "an active credit owner is sent back to the deck" do
    @user.update!(subscription_status: "active", subscription_ends_at: 1.month.from_now)
    own("credit")
    get new_presentation_purchase_path(@deck)
    assert_redirected_to presentation_path(@deck)
  end

  test "a former member cannot pay twice for a deck they already own" do
    @user.update!(subscription_status: "canceled", subscription_ends_at: 1.day.ago)
    own("credit")
    CreditTransaction.record!(user: @user, amount: 1, transaction_type: "granted")
    Stripe::Checkout::Session.expects(:create).never
    get new_presentation_purchase_path(@deck)
    assert_redirected_to presentation_path(@deck)
    assert_no_difference [ "CreditTransaction.count", "UserPresentation.count" ] do
      %w[direct credit].each do |method|
        post presentation_purchases_path(@deck), params: { purchase_method: method }
        assert_redirected_to presentation_path(@deck)
      end
    end
  end

  test "a former member can spend a saved credit from the deck page" do
    CreditTransaction.record!(user: @user, amount: 1, transaction_type: "granted")
    @user.update!(subscription_status: "canceled", subscription_ends_at: 1.day.ago)
    get presentation_path(@deck)
    assert_select "a[href=?]", new_presentation_purchase_path(@deck), text: /Use a credit/
    get new_presentation_purchase_path(@deck)
    assert_response :success
    assert_select "input[value=credit][checked]"
    assert_select "p", text: /Spend 1 credit and keep this deck/
    Stripe::Checkout::Session.expects(:create).never
    post presentation_purchases_path(@deck), params: { purchase_method: "credit" }
    assert_redirected_to presentation_path(@deck)
    assert_equal 0, @user.reload.credits
    assert @user.can_access_presentation?(@deck.id)
    assert UserPresentation.exists?(user: @user, presentation: @deck, purchase_type: "credit")
    follow_redirect!
    assert_select "#deck-actions", text: /Yours for good/
    assert_select "a[href=?]", new_presentation_purchase_path(@deck), count: 0
  end

  test "claiming a free deck twice leaves one row" do
    free = Presentation.create!(author: users(:admin), title: "Free Deck", content: "Story.", price: 0)
    free.update_column(:published, true)
    post presentation_purchases_path(free), params: { purchase_method: "direct" }
    post presentation_purchases_path(free), params: { purchase_method: "direct" }
    assert_equal 1, UserPresentation.where(user: @user, presentation: free).count
  end

  test "the library checks ownership with one query, not one per card" do
    5.times { |i| Presentation.create!(author: users(:admin), title: "Lib #{i}", content: "Story.", price: 5).update_column(:published, true) }
    queries = []
    sub = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
      queries << payload[:sql] if payload[:sql] =~ /FROM "user_presentations"/
    end
    get presentations_path
    assert_response :success
    assert_operator queries.size, :<=, 1, queries.join("\n")
  ensure
    ActiveSupport::Notifications.unsubscribe(sub)
  end
end
