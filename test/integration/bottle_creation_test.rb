require "test_helper"

class BottleCreationTest < ActionDispatch::IntegrationTest
  test "requires sign in" do
    get new_bottle_path
    assert_redirected_to new_user_session_path
  end

  test "creates a bottle and lands on its page" do
    sign_in users(:jane)
    assert_difference "Bottle.count", 1 do
      post bottles_path, params: { bottle: {
        name: "Redbreast 12", distillery: "Midleton", region: "Ireland",
        style: "Single Pot Still", abv: 40.0
      } }
    end
    bottle = Bottle.find_by!(name: "Redbreast 12")
    assert_equal users(:jane), bottle.created_by
    assert_redirected_to bottle_path(bottle)
  end

  test "near-match warns instead of creating, then creates when confirmed" do
    sign_in users(:jane)
    assert_no_difference "Bottle.count" do
      post bottles_path, params: { bottle: { name: "Eagle Rare" } }
    end
    assert_response :unprocessable_entity
    assert_match "Eagle Rare 10", response.body # the existing near-match, offered as a link

    assert_difference "Bottle.count", 1 do
      post bottles_path, params: { bottle: { name: "Eagle Rare" }, confirmed_duplicate: "1" }
    end
  end

  test "invalid bottle re-renders the form" do
    sign_in users(:jane)
    assert_no_difference "Bottle.count" do
      post bottles_path, params: { bottle: { name: "" } }
    end
    assert_response :unprocessable_entity
    assert_match(/can(&#39;|')t be blank/, response.body)
  end

  test "requires sign in for create" do
    assert_no_difference "Bottle.count" do
      post bottles_path, params: { bottle: { name: "Sneaky Bottle" } }
    end
    assert_redirected_to new_user_session_path
  end

  # ---- word-based matching ("Did you mean") ---------------------------------
  def bardstown
    @bardstown ||= Bottle.create!(name: "Bardstown Bourbon Company Collaborative Series Silver Oak")
  end

  test "a shorter way of writing an existing bottle is offered instead of creating a second one" do
    bardstown
    sign_in users(:jane)
    assert_no_difference "Bottle.count" do
      post bottles_path, params: { bottle: { name: "bardstown silver oak" } }
    end
    assert_response :unprocessable_entity
    assert_select "h2", text: "Did you mean one of these?"
    assert_select "form[action=?]", use_bottle_path(bardstown) do
      assert_select "input[name=typed_name][value=?]", "bardstown silver oak"
    end
    assert_select "a[href=?]", bottle_path(bardstown)
    assert_select "input[name=confirmed_duplicate][value='1']"
  end

  test "the add form shows candidates as soon as it opens with a name" do
    bardstown
    sign_in users(:jane)
    get new_bottle_path(name: "bardstown silver oak")
    assert_response :success
    assert_select "form[action=?]", use_bottle_path(bardstown)
  end

  test "the same bottle written another way is marked as the same bottle and listed first" do
    Bottle.create!(name: "Eagle Rare 17", distillery: "Buffalo Trace")
    sign_in users(:jane)
    post bottles_path, params: { bottle: { name: "Eagle Rare 10 Year Old" } }
    assert_response :unprocessable_entity
    assert_select "[data-match]:first-of-type", text: /Eagle Rare 10, Buffalo Trace/
    assert_select "[data-match]:first-of-type", text: /This looks like the same bottle/
    assert_select "[data-match]", text: /Eagle Rare 17/
    assert_select "[data-match]", text: /This looks like the same bottle/, count: 1
  end

  test "a bottle with no near match is created at once" do
    sign_in users(:jane)
    assert_difference "Bottle.count", 1 do
      post bottles_path, params: { bottle: { name: "Glenfiddich 12", distillery: "Glenfiddich" } }
    end
  end

  test "choosing an existing bottle saves what was typed as an alias, and the next person matches it directly" do
    bardstown
    sign_in users(:jane)
    assert_difference "BottleAlias.count", 1 do
      post use_bottle_path(bardstown), params: { typed_name: "Bardstown Silver Oak" }
    end
    assert_redirected_to bottle_path(bardstown)
    saved = bardstown.aliases.last
    assert_equal [ "Bardstown Silver Oak", "bardstown silver oak", "member", users(:jane) ],
                 [ saved.name, saved.normalized, saved.source, saved.created_by ]
    assert Bottle.match("bardstown silver oak").first.same?

    assert_no_difference "BottleAlias.count" do
      post use_bottle_path(bardstown), params: { typed_name: "bardstown  silver oak" }
    end
  end

  test "choosing an existing bottle returns to where the member came from" do
    bardstown
    sign_in users(:jane)
    post use_bottle_path(bardstown), params: { typed_name: "bardstown silver oak", return_to: "/reviews/start" }
    assert_redirected_to "/reviews/start"
    post use_bottle_path(bardstown), params: { typed_name: "bardstown silver oak", return_to: "//evil.example" }
    assert_redirected_to bottle_path(bardstown)
  end

  test "an alias is only saved for a name that plausibly is that bottle" do
    sign_in users(:jane)
    assert_no_difference "BottleAlias.count" do
      post use_bottle_path(bottles(:lagavulin)), params: { typed_name: "Ardbeg 10" }          # unrelated
      post use_bottle_path(bottles(:lagavulin)), params: { typed_name: "Lagavulin 8" }        # a different age
      post use_bottle_path(bottles(:lagavulin)), params: { typed_name: "Lagavulin 16 Year" }  # the name itself
      post use_bottle_path(bottles(:lagavulin)), params: { typed_name: "" }
    end
    assert_redirected_to bottle_path(bottles(:lagavulin))
  end

  test "choosing an existing bottle requires sign in" do
    assert_no_difference "BottleAlias.count" do
      post use_bottle_path(bottles(:lagavulin)), params: { typed_name: "Laga 16" }
    end
    assert_redirected_to new_user_session_path
  end

  test "the old address of a merged bottle redirects to the bottle that was kept" do
    BottleSlugRedirect.create!(slug: "bardstown-silver-oak", bottle: bottles(:lagavulin))
    get "/bottles/bardstown-silver-oak"
    assert_response :moved_permanently
    assert_redirected_to bottle_path(bottles(:lagavulin))
    get "/bottles/never-existed"
    assert_response :not_found
  end
end
