require "test_helper"

# Heading levels never skip downward (an h2 is followed by an h3, not an h4):
# screen readers navigate by level, so a skipped level reads as a missing
# section. Going back up any number of levels is fine.
class HeadingOrderTest < ActionDispatch::IntegrationTest
  def assert_sound_heading_order(path)
    get path
    assert_response :success
    headings = css_select("h1, h2, h3, h4, h5, h6").map { |h| [ h.name[1].to_i, h.text.squish ] }
    assert_equal 1, headings.first&.first, "#{path} should start with an h1"
    headings.each_cons(2) do |(above, above_text), (level, text)|
      assert level <= above + 1,
        "#{path}: h#{above} \"#{above_text}\" is followed by h#{level} \"#{text}\" (skips a level)"
    end
  end

  setup do
    @deck = Presentation.create!(author: users(:admin), title: "Heading Deck", content: "A story.", price: 9.99, category: "Bourbon")
    @deck.update_columns(published: true)
  end

  %w[/ /presentations /societies /reviews /membership /auth /contact].each do |path|
    test "#{path} has no skipped heading level" do
      assert_sound_heading_order path
    end
  end

  test "the library's deck cards sit directly under the page heading" do
    get presentations_path
    assert_select "article.deck-listing h2", minimum: 1
    assert_select "article.deck-listing h3", count: 0
  end

  test "a deck page has no skipped heading level" do
    assert_sound_heading_order presentation_path(@deck)
  end
end
