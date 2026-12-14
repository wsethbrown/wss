require "test_helper"

class MembershipWordingTest < ActionDispatch::IntegrationTest
  INCLUDED = "Selected decks are included with your membership.".freeze
  CREDIT_DECKS = "A credit buys a deck you keep. You can spend your remaining credits after you cancel.".freeze

  test "the benefits list names included decks and keeps credit decks honest" do
    assert_includes Membership::BENEFITS, INCLUDED
    assert_includes Membership::BENEFITS, CREDIT_DECKS
    assert_not Membership::BENEFITS.any? { |b| b.include?("they lock") }
    assert_not Membership::BENEFITS.any? { |b| b.downcase.include?("short deck") }
  end

  test "the membership page lists both lines" do
    get membership_path
    assert_response :success
    assert_select "li", text: /#{Regexp.escape(INCLUDED)}/
    assert_select "li", text: /#{Regexp.escape(CREDIT_DECKS)}/
  end

  test "the purchase page tells a non-member what membership gives" do
    deck = Presentation.create!(author: users(:admin), title: "Wording Deck", content: "Story.", price: 15)
    deck.update_column(:published, true)
    sign_in users(:john)
    get new_presentation_purchase_path(deck)
    assert_response :success
    assert_select "p", text: /Full memberships include one deck credit a month\./
    assert_no_match(/most months|cheaper than one deck/, response.body)
  end
end
