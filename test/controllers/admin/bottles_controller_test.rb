require "test_helper"

class Admin::BottlesControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup { sign_in users(:admin) }

  def image_upload = fixture_file_upload("sample_review.jpg", "image/jpeg")

  test "index lists bottles" do
    get admin_bottles_path
    assert_response :success
    assert_select "body", /#{bottles(:eagle_rare).name}/
  end

  test "show renders reviews with a pin form" do
    get admin_bottle_path(bottles(:eagle_rare))
    assert_response :success
  end

  test "admin can pin a label image" do
    bottle = bottles(:eagle_rare)
    patch pin_image_admin_bottle_path(bottle), params: { bottle: { pinned_label_image: image_upload } }
    assert_redirected_to admin_bottle_path(bottle)
    assert bottle.reload.pinned_label_image.attached?
  end

  test "admin gets alert when no image chosen for pin" do
    bottle = bottles(:eagle_rare)
    patch pin_image_admin_bottle_path(bottle), params: { bottle: { pinned_label_image: nil } }
    assert_redirected_to admin_bottle_path(bottle)
    assert_equal "Choose an image to pin.", flash[:alert]
  end

  test "admin can unpin" do
    bottle = bottles(:eagle_rare)
    bottle.pinned_label_image.attach(io: File.open(file_fixture("sample_review.jpg")), filename: "p.jpg", content_type: "image/jpeg")
    perform_enqueued_jobs do
      delete unpin_image_admin_bottle_path(bottle)
    end
    assert_not bottle.reload.pinned_label_image.attached?
  end

  test "admin can delete a review's images without deleting the review" do
    review = reviews(:john_eagle_rare)
    review.images.attach(io: File.open(file_fixture("sample_review.jpg")), filename: "x.jpg", content_type: "image/jpeg")
    perform_enqueued_jobs do
      delete destroy_image_admin_bottle_review_path(review.bottle, review)
    end
    assert_redirected_to admin_bottle_path(review.bottle)
    assert_not review.reload.images.attached?
  end

  test "admin can delete a review outright" do
    review = reviews(:john_eagle_rare)
    assert_difference "Review.count", -1 do
      delete admin_bottle_review_path(review.bottle, review)
    end
  end

  test "non-admin gets redirected" do
    sign_out users(:admin)
    sign_in users(:john)
    get admin_bottles_path
    assert_redirected_to root_path
  end

  test "non-admin cannot pin, unpin, or delete" do
    sign_out users(:admin)
    sign_in users(:john)
    review = reviews(:john_eagle_rare)
    bottle = review.bottle
    review.images.attach(io: File.open(file_fixture("sample_review.jpg")), filename: "x.jpg", content_type: "image/jpeg")

    assert_no_difference "Review.count" do
      patch pin_image_admin_bottle_path(bottle), params: { bottle: { pinned_label_image: image_upload } }
      assert_redirected_to root_path
      delete unpin_image_admin_bottle_path(bottle)
      assert_redirected_to root_path
      delete destroy_image_admin_bottle_review_path(bottle, review)
      assert_redirected_to root_path
      delete admin_bottle_review_path(bottle, review)
      assert_redirected_to root_path
    end
    assert_not bottle.reload.pinned_label_image.attached?
    assert review.reload.images.attached?
  end

  test "a review addressed under the wrong bottle's URL is not found" do
    other_bottle = bottles(:lagavulin)
    review = reviews(:john_eagle_rare)
    assert_not_equal other_bottle, review.bottle

    assert_no_difference "Review.count" do
      delete admin_bottle_review_path(other_bottle, review)
      assert_response :not_found
    end
  end

  test "admin can view the edit form" do
    get edit_admin_bottle_path(bottles(:eagle_rare))
    assert_response :success
    assert_select "input[name='bottle[name]'][value=?]", bottles(:eagle_rare).name
  end

  test "admin can update bottle fields" do
    bottle = bottles(:eagle_rare)
    patch admin_bottle_path(bottle), params: { bottle: {
      name: "Eagle Rare 10 Year", distillery: "Buffalo Trace Distillery",
      region: "Kentucky", style: "Bourbon", abv: "45.5"
    } }
    assert_redirected_to admin_bottle_path(bottle)
    bottle.reload
    assert_equal "Eagle Rare 10 Year", bottle.name
    assert_equal "Buffalo Trace Distillery", bottle.distillery
    assert_equal "45.5".to_d, bottle.abv
  end

  test "admin edit renaming a bottle does not change its slug" do
    bottle = bottles(:eagle_rare)
    original_slug = bottle.slug
    patch admin_bottle_path(bottle), params: { bottle: { name: "Totally Different Name" } }
    assert_equal original_slug, bottle.reload.slug
    assert_equal "Totally Different Name", bottle.name
  end

  test "admin update with invalid data re-renders the edit form" do
    bottle = bottles(:eagle_rare)
    patch admin_bottle_path(bottle), params: { bottle: { name: "", abv: "500" } }
    assert_response :unprocessable_entity
    assert_not_equal "", bottle.reload.name
  end

  test "non-admin cannot edit or update a bottle" do
    sign_out users(:admin)
    sign_in users(:john)
    bottle = bottles(:eagle_rare)
    get edit_admin_bottle_path(bottle)
    assert_redirected_to root_path
    patch admin_bottle_path(bottle), params: { bottle: { name: "Hijacked" } }
    assert_redirected_to root_path
    assert_not_equal "Hijacked", bottle.reload.name
  end

  # ---- closest official names (the hidden reference list) -------------------
  test "a bottle's page shows the closest official names, read only, with the list each came from" do
    ReferenceBottle.create!(name: "Eagle Rare Single Barrel 10 Year Bourbon", raw_name: "EAGLE RARE SINGLE BARREL 10 YR BOURBON",
                            source: "or", source_ref: "1", style: "Bourbon", age: 10, proof: 90, size_ml: 750)
    ReferenceBottle.create!(name: "Eagle Rare Kentucky Straight Bourbon Whiskey", raw_name: "EAGLE RARE KSBW", source: "ct",
                            source_ref: "LBD.1", producer: "Sazerac Co Inc")
    ReferenceBottle.create!(name: "Eagle Rare 17 Year Old", raw_name: "EAGLE RARE 17YR OLD", source: "ct", source_ref: "LBD.2", age: 17)
    ReferenceBottle.create!(name: "Old Forester 1920", raw_name: "OLD FORESTER 1920", source: "or", source_ref: "2")

    get admin_bottle_path(bottles(:eagle_rare))
    assert_response :success
    assert_select "#official-names h2", "Closest official names"
    assert_select "#official-names li", 2
    assert_select "#official-names li:first-child", /Eagle Rare Single Barrel 10 Year Bourbon/
    assert_select "#official-names li:first-child", /Bourbon, 10 year, 90 proof, from Oregon price list/
    assert_select "#official-names li", /registered by Sazerac Co Inc, from Connecticut brand registrations/
    assert_select "#official-names", text: /Old Forester|17 Year/, count: 0
    assert_select "#official-names a, #official-names form, #official-names button", false, "nothing to act on"
  end

  test "a bottle with no official name close to it says so" do
    get admin_bottle_path(bottles(:eagle_rare))
    assert_select "#official-names p", "Nothing in the reference lists looks like this name."
  end

  test "official names never appear on the public bottle page" do
    ReferenceBottle.create!(name: "Eagle Rare 17 Year Old", raw_name: "EAGLE RARE 17YR OLD", source: "ct", source_ref: "LBD.1")
    get bottle_path(bottles(:eagle_rare))
    assert_response :success
    assert_no_match(/17 Year Old|official names|Connecticut|Oregon price/i, response.body)
  end

  # ---- duplicates, merge, alternate names -----------------------------------
  def duplicate_pair
    @keep ||= Bottle.create!(name: "Bardstown Bourbon Company Collaborative Series Silver Oak")
    @dupe ||= Bottle.create!(name: "Bardstown Silver Oak")
    [ @keep, @dupe ]
  end

  test "a bottle's page lists possible duplicates with a merge link" do
    keep, dupe = duplicate_pair
    get admin_bottle_path(keep)
    assert_response :success
    assert_select "#possible-duplicates a[href=?]", merge_admin_bottle_path(keep, other: dupe.slug), text: "Merge into this bottle"
    assert_select "#possible-duplicates a[href=?]", admin_bottle_path(keep), count: 0
  end

  test "the duplicates page lists likely pairs across the catalog" do
    keep, dupe = duplicate_pair
    get duplicates_admin_bottles_path
    assert_response :success
    assert_select "td a", text: keep.display_name
    assert_select "td a", text: dupe.display_name
    assert_select "a", text: "Review merge"
  end

  test "the duplicates page does not run more queries for more pairs" do
    count = lambda do
      queries = 0
      counter = ->(*, payload) { queries += 1 unless payload[:name].in?(%w[SCHEMA TRANSACTION]) }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { get duplicates_admin_bottles_path }
      queries
    end
    duplicate_pair
    get duplicates_admin_bottles_path # warm
    few = count.call
    6.times { |i| 2.times { Bottle.create!(name: "Glen Example Cask #{i} Reserve") } }
    assert_operator count.call, :<=, few + 2
  end

  test "the merge confirmation shows what will move and changes nothing" do
    keep, dupe = duplicate_pair
    Review.create!(user: users(:jane), bottle: dupe, rating: 4.0)
    assert_no_difference [ "Bottle.count", "BottleAlias.count" ] do
      get merge_admin_bottle_path(keep, other: dupe.slug)
    end
    assert_response :success
    assert_select "h2", text: /What moves to/
    assert_select "form[action=?] input[name=other][value=?]", merge_admin_bottle_path(keep), dupe.slug
    assert_select "a[href=?]", merge_admin_bottle_path(dupe, other: keep.slug), text: "Keep the other bottle instead"
  end

  test "an overlapping review blocks a previously confirmed merge and removes the submit action" do
    keep, dupe = duplicate_pair
    Review.create!(user: users(:jane), bottle: dupe, rating: 4.0)
    get merge_admin_bottle_path(keep, other: dupe.slug)
    assert_select "form[action=?]", merge_admin_bottle_path(keep)
    Review.create!(user: users(:jane), bottle: keep, rating: 3.0)
    assert_no_difference [ "Bottle.count", "Review.count" ] do
      post merge_admin_bottle_path(keep), params: { other: dupe.slug }
    end
    assert_redirected_to admin_bottle_path(keep)
    assert_match(/both reviews/i, flash[:alert])
    get merge_admin_bottle_path(keep, other: dupe.slug)
    assert_select "[role=alert]", text: /1 pair of reviews/
    assert_select "form[action=?]", merge_admin_bottle_path(keep), count: 0
    assert_select "a[href=?]", admin_bottle_path(dupe, anchor: "reviews")
    assert_select "a[href=?]", admin_bottle_path(keep, anchor: "reviews")
  end

  test "a full admin merges a duplicate into the bottle kept" do
    keep, dupe = duplicate_pair
    review = Review.create!(user: users(:jane), bottle: dupe, rating: 4.0)
    assert_difference "Bottle.count", -1 do
      post merge_admin_bottle_path(keep), params: { other: dupe.slug }
    end
    assert_redirected_to admin_bottle_path(keep)
    assert_equal keep.id, review.reload.bottle_id
    assert_includes keep.aliases.pluck(:name), "Bardstown Silver Oak"

    get bottle_path(dupe.slug)
    assert_redirected_to bottle_path(keep)
    assert_response :moved_permanently
  end

  test "a limited admin is refused the merge and its confirmation, and sees no merge link" do
    keep, dupe = duplicate_pair
    sign_out users(:admin)
    sign_in users(:limited_admin)

    assert_no_difference "Bottle.count" do
      post merge_admin_bottle_path(keep), params: { other: dupe.slug }
    end
    assert_response :redirect
    assert_equal "Your admin role does not have delete rights.", flash[:alert]

    get merge_admin_bottle_path(keep, other: dupe.slug)
    assert_response :redirect

    get admin_bottle_path(keep)
    assert_response :success
    assert_select "a", text: "Merge into this bottle", count: 0
    assert_select "#possible-duplicates", text: /needs a full admin/
  end

  test "a merge needs another bottle" do
    keep, = duplicate_pair
    assert_no_difference "Bottle.count" do
      post merge_admin_bottle_path(keep), params: { other: keep.slug }
      post merge_admin_bottle_path(keep), params: { other: "no-such-bottle" }
      post merge_admin_bottle_path(keep)
    end
    assert_redirected_to admin_bottle_path(keep)
    assert_equal "Choose another bottle to merge into this one.", flash[:alert]
  end

  test "a non-admin cannot merge or touch alternate names" do
    keep, dupe = duplicate_pair
    existing = BottleAlias.create!(bottle: keep, name: "BBC Silver Oak", source: "admin")
    sign_out users(:admin)
    sign_in users(:john)
    assert_no_difference [ "Bottle.count", "BottleAlias.count" ] do
      post merge_admin_bottle_path(keep), params: { other: dupe.slug }
      assert_redirected_to root_path
      post admin_bottle_aliases_path(keep), params: { bottle_alias: { name: "Sneaky" } }
      assert_redirected_to root_path
      delete admin_bottle_alias_path(keep, existing)
      assert_redirected_to root_path
    end
    get duplicates_admin_bottles_path
    assert_redirected_to root_path
  end

  test "an admin adds an alternate name on the edit page, and a duplicate or empty one is refused" do
    bottle = bottles(:lagavulin)
    assert_difference "BottleAlias.count", 1 do
      post admin_bottle_aliases_path(bottle), params: { bottle_alias: { name: "Laga 16" } }
    end
    assert_redirected_to edit_admin_bottle_path(bottle)
    assert_equal [ "Laga 16", "admin", users(:admin) ], bottle.aliases.last.then { |a| [ a.name, a.source, a.created_by ] }

    assert_no_difference "BottleAlias.count" do
      post admin_bottle_aliases_path(bottle), params: { bottle_alias: { name: "laga  16" } }
      post admin_bottle_aliases_path(bottle), params: { bottle_alias: { name: "the whiskey" } }
    end
    assert_match "was not added", flash[:alert]

    get edit_admin_bottle_path(bottle)
    assert_select "#alternate-names li", text: /Laga 16/
    assert_select "#alternate-names form[action=?]", admin_bottle_alias_path(bottle, bottle.aliases.last)
  end

  test "a full admin removes an alternate name; a limited admin can add but not remove" do
    bottle = bottles(:lagavulin)
    existing = BottleAlias.create!(bottle: bottle, name: "Laga 16", source: "member")
    other_bottles = BottleAlias.create!(bottle: bottles(:eagle_rare), name: "ER10", source: "admin")

    delete admin_bottle_alias_path(bottle, other_bottles)
    assert_response :not_found
    assert BottleAlias.exists?(other_bottles.id)

    sign_out users(:admin)
    sign_in users(:limited_admin)
    assert_no_difference "BottleAlias.count" do
      delete admin_bottle_alias_path(bottle, existing)
    end
    assert_difference "BottleAlias.count", 1 do
      post admin_bottle_aliases_path(bottle), params: { bottle_alias: { name: "Lagavulin Sixteen" } }
    end
    get edit_admin_bottle_path(bottle)
    assert_select "#alternate-names form[action=?]", admin_bottle_alias_path(bottle, existing), count: 0

    sign_out users(:limited_admin)
    sign_in users(:admin)
    assert_difference "BottleAlias.count", -1 do
      delete admin_bottle_alias_path(bottle, existing)
    end
  end
end
