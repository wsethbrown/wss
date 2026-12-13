require "test_helper"

class BottlesControllerTest < ActionDispatch::IntegrationTest
  test "adding a bottle queues its photo for approval instead of publishing the upload" do
    sign_in users(:john)
    file = Rails.root.join("app/assets/images/catalog/lagavulin-16.webp")
    post bottles_path, params: { consent: "1", bottle: { name: "Redbreast 12", label_image: Rack::Test::UploadedFile.new(file, "image/webp") } }
    bottle = Bottle.find_by!(name: "Redbreast 12")
    assert_not bottle.label_image.attached?
    assert_nil bottle.display_image
    assert bottle.bottle_photos.pending.sole.image.attached?
  end

  test "missing permission leaves the bottle form editable without storing the image" do
    sign_in users(:john)
    assert_no_difference [ "Bottle.count", "BottlePhoto.count", "ActiveStorage::Blob.count" ] do
      post bottles_path, params: { bottle: { name: "Redbreast 12", label_image: fixture_file_upload("sample_review.jpg", "image/jpeg") } }
    end
    assert_response :unprocessable_entity
    assert_select "input[value=?]", "Redbreast 12"
    assert_match(/permission to publish/, response.body)
  end
end
