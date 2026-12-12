require "test_helper"

# A page's headings step down one level at a time. A jump (an h1 followed by an
# h3, an h2 by an h4) breaks the outline screen readers navigate by.
class HeadingOutlineTest < ActionDispatch::IntegrationTest
  def assert_no_skipped_heading_levels
    levels = css_select("h1, h2, h3, h4, h5, h6").map { |h| [ h.name[1].to_i, h.text.squish ] }
    assert levels.any?, "expected the page to have headings"
    levels.each_cons(2) do |(above, above_text), (below, below_text)|
      assert below <= above + 1,
        "h#{above} #{above_text.inspect} is followed by h#{below} #{below_text.inspect}"
    end
  end

  test "the homepage outline skips no level" do
    get root_path
    assert_response :success
    assert_no_skipped_heading_levels
  end

  test "the library outline skips no level, with a deck on the page" do
    deck = Presentation.create!(author: users(:admin), title: "Outline Deck", content: "A story.", price: 5)
    deck.update_column(:published, true)
    get presentations_path
    assert_response :success
    assert_select "h2", text: "Outline Deck"
    assert_no_skipped_heading_levels
  end
end
