require "test_helper"

class CatalogPhotosTest < ActionDispatch::IntegrationTest
  setup do
    @bottle = bottles(:lagavulin)
    sign_in users(:john)
  end

  def upload
    Rack::Test::UploadedFile.new(Rails.root.join("app/assets/images/catalog/lagavulin-16.webp"), "image/webp")
  end

  def submit(bottle = @bottle)
    post bottle_photos_path(bottle), params: { consent: "1", photo: upload }
    assert_response :see_other
    bottle.bottle_photos.pending.first!
  end

  test "consent, a signed-in member and a usable, decodable image are required" do
    assert_no_difference "BottlePhoto.count" do
      post bottle_photos_path(@bottle), params: { photo: upload }
      assert_match(/permission/, flash[:alert])
      post bottle_photos_path(@bottle), params: { consent: "1", photo: fixture_file_upload("sample_review.txt", "image/jpeg") }
      assert_match(/JPEG/, flash[:alert])
      post bottle_photos_path(@bottle), params: { consent: "1", photo: fixture_file_upload("sample_review.jpg", "image/jpeg") }
      assert_match(/larger/, flash[:alert])
      sign_out users(:john)
      post bottle_photos_path(@bottle), params: { consent: "1", photo: upload }
      assert_response :redirect
    end
  end

  test "staff review a sanitized photo before it replaces a stock image" do
    photo = submit
    blob = photo.image.blob
    assert_equal "image/webp", photo.image.content_type
    assert_equal "bottle.webp", photo.image.filename.to_s
    assert_no_difference("BottlePhoto.count") { submit }
    get bottle_path(@bottle)
    assert_select "img[src*='lagavulin-16']"
    assert_select "p", /awaiting staff review/
    patch admin_bottle_photo_path(@bottle, photo), params: { decision: "approved" }
    assert_equal "pending", photo.reload.status
    assert_not @bottle.reload.pinned_label_image.attached?
    sign_in users(:admin)
    get admin_bottles_path(queue: "submissions")
    assert_select "a[href=?]", admin_bottle_path(@bottle)
    get admin_bottle_path(@bottle)
    assert_select "button", "Approve and pin"
    patch admin_bottle_photo_path(@bottle, photo), params: { decision: "approved" }
    assert_equal users(:admin), photo.reload.reviewer
    assert_equal blob, @bottle.reload.pinned_label_image.blob
    assert_not photo.image.attached?
    patch admin_bottle_photo_path(@bottle, photo), params: { decision: "declined" }
    assert_equal "approved", photo.reload.status
    get bottle_path(@bottle)
    assert_select "img[src*='lagavulin-16']", count: 0
    get search_bottles_path, params: { q: "lagavulin" }, as: :json
    assert_match(/representations/, response.parsed_body.first["photo_url"])
  end

  test "a merge preserves submissions and does not discard competing photos" do
    photo = submit
    other = bottles(:ardbeg_10)
    second = submit(other)
    merge = -> { Bottles::Merge.new(keep: other, merge: @bottle, admin: users(:admin)).call }
    assert_not merge.call.success?
    sign_in users(:admin)
    patch admin_bottle_photo_path(other, second), params: { decision: "declined" }
    assert_not second.reload.image.attached?
    assert merge.call.success?
    assert_equal other, photo.reload.bottle
    assert_equal "Lagavulin 16", photo.submitted_name
  end

  test "only exact releases receive photos, and the URL stays outside the signed prefill" do
    assert Bottles::Photographs.asset(@bottle)
    @bottle.abv = 50
    assert_nil Bottles::Photographs.asset(@bottle)
    @bottle.assign_attributes(abv: 43, name: "Lagavulin 16 Special Edition")
    assert_nil Bottles::Photographs.asset(@bottle)
    @bottle.assign_attributes(name: "Old Overholt", abv: nil)
    assert_nil Bottles::Photographs.asset(@bottle)
    @bottle.abv = 40
    assert Bottles::Photographs.asset(@bottle)
    @bottle.abv = 43
    assert_nil Bottles::Photographs.asset(@bottle)
    Bottles::Reference::World.call
    get reference_bottles_path, params: { q: "Connemara", picker: "1" }, as: :json
    suggestion = response.parsed_body.find { |s| s["name"] == "Connemara Original" }
    assert_match(/connemara-original/, suggestion.fetch("photo_url"))
    get new_bottle_path, params: { suggestion: suggestion.fetch("suggestion") }
    assert_response :success
    assert_select "input[value=?]", "Connemara Original"
    assert_select "input[value=?]", "Ireland"
  end

  test "international suggestions are repeatable and collapse overlapping trade records" do
    result = Bottles::Reference::World.call
    assert_empty result.skipped
    assert_equal result.read, Bottles::Reference::World.call.unchanged
    assert_operator ReferenceBottle.where(source: "world").distinct.count(:category), :>=, 13
    ReferenceBottle.create!(name: "Redbreast 12 Years Old Whisky Irish", raw_name: "REDBREAST", style: "Irish", source: "ct", source_ref: "RB")
    rows = ReferenceBottle.suggest("Redbreast 12", limit: 10)
    assert rows.any? { |r| r.sources.sort == %w[ct world] }
    assert rows.any? { |r| r.name.include?("Cask Strength") }
    Bottles::Photographs::INDEX.each_value do |path, _|
      assert Rails.root.join("app/assets/images", path).file?
      assert Rails.root.join("app/assets/images", path.sub(".webp", "-thumb.webp")).file?
    end
  end
end
