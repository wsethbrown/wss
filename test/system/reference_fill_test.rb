require "application_system_test_case"

# The add-a-bottle form in a real browser: typing a name offers "fill in"
# suggestions from the hidden reference list, and choosing one fills the form
# without saving anything (reference-fill controller).
class ReferenceFillTest < ApplicationSystemTestCase
  setup do
    @user = users(:john)
    ReferenceBottle.create!(name: "Talisker 10 Year", raw_name: "TALISKER 10 YEAR", source: "or", source_ref: "1",
                            style: "Single Malt Scotch", age: 10, proof: 91.6, size_ml: 750)
    ReferenceBottle.create!(name: "Talisker Storm", raw_name: "TALISKER STORM", source: "ct", source_ref: "LBD.1",
                            producer: "Diageo Americas Supply Inc")
  end

  def sign_in_member
    visit_sign_in_page
    fill_in "magic-link-email", with: @user.email
    find("#password-toggle").click
    fill_in "signin-password", with: "password"
    within("#password-signin") { click_button "Sign in" }
    assert_link "Sign out"
  end

  test "typing a name offers reference names, and choosing one fills the form for review" do
    sign_in_member
    visit new_bottle_path
    assert_no_text "Is it one of these?"

    fill_in "Bottle name", with: "talisker"
    assert_text "Is it one of these? Choose one to fill in the form."
    assert_text "Talisker 10 Year"
    assert_text "Single Malt Scotch, 10 year, 45.8% ABV"
    assert_text "Talisker Storm"
    assert_no_text "Diageo"

    fill_in "Style", with: "My own style"
    assert_no_difference -> { Bottle.count } do
      find("button[aria-label='Fill in Talisker 10 Year']").click
      assert_text "Filled in. Check the details, then add the bottle."
    end
    assert_field "Bottle name", with: "Talisker 10 Year"
    assert_field "ABV %", with: "45.8"
    assert_field "Style", with: "My own style" # what the member typed is kept
    assert_no_text "Is it one of these?"

    click_button "Add the bottle"
    assert_text "Talisker 10 Year is on the shelf."
    bottle = Bottle.find_by!(name: "Talisker 10 Year")
    assert_nil bottle.source
    assert_equal @user, bottle.created_by
  end

  test "a name the catalog already has offers nothing" do
    sign_in_member
    visit new_bottle_path
    fill_in "Bottle name", with: "talisker"
    assert_text "Talisker Storm"

    fill_in "Bottle name", with: bottles(:eagle_rare).name
    assert_no_text "Is it one of these?"
  end
end
