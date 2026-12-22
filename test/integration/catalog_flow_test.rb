require "test_helper"

class CatalogFlowTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:admin)
    @member = users(:john)
    @event = events(:mystery_flight)
    @bottle = bottles(:eagle_rare)
    sign_in @member
  end

  test "a picker suggestion prefills the review path without creating a public bottle" do
    ReferenceBottle.create!(source: "or", source_ref: "mock", raw_name: "SKYE", name: "Skye 14 Year", style: "Scotch", proof: 94)
    assert_no_difference "Bottle.count" do
      get reference_bottles_path, params: { picker: "1", q: "Skye" }, as: :json
      token = response.parsed_body.first.fetch("suggestion")
      get new_bottle_path(suggestion: token, review: 1)
      assert_select "#bottle_name[value='Skye 14 Year']"
      assert_select "#bottle_abv[value='47.0']"
      assert_select "input[name=review][value='1']"
    end
  end

  test "confirming an identical entry uses the catalog but a different proof is distinct" do
    assert_no_difference "Bottle.count" do
      post bottles_path, params: { bottle: { name: "  eagle   rare 10 ", abv: 45 }, confirmed_duplicate: "1", review: "1" }
      assert_redirected_to new_bottle_review_path(@bottle)
    end
    assert_difference "Bottle.count" do
      post bottles_path, params: { bottle: { name: @bottle.name, abv: 55, distillery: @bottle.distillery } }
    end
  end

  test "different strengths do not become a proposed duplicate pair" do
    other = Bottle.create!(name: @bottle.name, abv: 55)
    assert_not Bottles::DuplicatePairs.call.any? { |pair| [ pair.first, pair.second ].sort_by(&:id) == [ @bottle, other ].sort_by(&:id) }
  end

  test "a repeated regional term and unreadable listing do not duplicate the same suggestion" do
    [ "Redbreast Irish Whiskey 12 Year", "Redbreast 12 Years Old Whisky Irish", "Redbeast Lustau Edition Irish Whiskey" ].each_with_index do |name, i|
      ReferenceBottle.create!(source: "ct", source_ref: i.to_s, name: name, raw_name: name, style: "Irish")
    end
    assert_equal 1, ReferenceBottle.suggest("Redbreast 12").size
    assert_empty ReferenceBottle.suggest("Redbeast Lustau")
  end

  test "use this bottle retains both entry points" do
    post use_bottle_path(@bottle), params: { review: "1" }
    assert_redirected_to new_bottle_review_path(@bottle)
    path = society_event_path(@event.society, @event)
    post use_bottle_path(@bottle), params: { return_to: path }
    assert_redirected_to "#{path}?selected_bottle=#{@bottle.id}#add-pour"
  end

  test "staff review is versioned, restricted and reopened by identity changes" do
    path = check_catalog_admin_bottle_path(@bottle)
    version = @bottle.updated_at.iso8601(6)
    patch path, params: { version: version }
    assert_nil @bottle.reload.catalog_checked_at
    sign_in @admin
    get admin_bottles_path(queue: "photos")
    assert_response :success
    get admin_bottles_path(queue: "unchecked")
    assert_select "a[href=?]", admin_bottle_path(@bottle)
    patch path, params: { version: "stale" }
    assert_nil @bottle.reload.catalog_checked_at
    patch path, params: { version: version }
    assert_equal @admin, @bottle.reload.catalog_checked_by
    get admin_bottles_path(queue: "unchecked")
    assert_select "a[href=?]", admin_bottle_path(@bottle), count: 0
    @bottle.update!(abv: 53)
    assert_nil @bottle.reload.catalog_checked_at
  end

  test "merging preserves draft order and never removes the active pour" do
    old = @event.event_bottles.first.bottle
    keep = Bottle.create!(name: "Replacement")
    draft = EventDraft.create!(society: @event.society, user: @admin, plan: { lineup: [ old.id, keep.id, bottles(:ardbeg_10).id ] })
    session = TastingSession.new(@event, @admin)
    travel_to @event.tasting_opens_at
    session.change!("start", nil)
    merger = Bottles::Merge.new(keep: keep, merge: old, admin: @admin)
    assert_not merger.call.success?
    assert_equal old.id, draft.reload.lineup.first
    session.change!("finish", @event.current_pour_id)
    assert merger.call.success?
    assert_equal [ keep.id, bottles(:ardbeg_10).id ], draft.reload.lineup
  end
end
