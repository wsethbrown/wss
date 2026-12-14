require "test_helper"

class DeckCoverArtTest < ActionDispatch::IntegrationTest
  test "the library and listing use the same credited art and keep real preview slides" do
    deck = Presentation.create!(title: "American Rye", author: users(:admin), content: "A rye tasting.", price: 5)
    3.times do |i|
      deck.slide_images.attach(io: File.open(Rails.root.join("app/assets/images/wss-logo.jpg")),
                               filename: "slide#{i}.jpg", content_type: "image/jpeg")
    end
    deck.update_column(:published, true)
    get presentations_path
    assert_response :success
    assert_select "article img[src*='covers/american-rye']"
    assert_select "details a", text: "Ivan Radic"
    get presentation_path(deck)
    assert_response :success
    assert_select "header figure img[src*='covers/american-rye']"
    assert_select "figcaption a[rel=license]", text: "CC BY 2.0"
    assert_select "img[alt='Slide 1'][src*='active_storage']"
  end

  test "all catalog artwork exists and carries its attribution" do
    DeckCoverArt::COVERS.each_value do |art|
      assert Rails.root.join("app/assets/images", art.image).file?, art.image
      assert art.author.present? && art.alt.present?, art.image
      next unless art.license&.start_with?("CC ")
      assert_match %r{\Ahttps://creativecommons.org/licenses/}, art.license_url
      assert_match %r{\Ahttps://}, art.source
    end
  end
end
