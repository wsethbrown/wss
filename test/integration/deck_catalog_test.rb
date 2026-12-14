require "test_helper"

class DeckCatalogTest < ActionDispatch::IntegrationTest
  setup do
    @deck = Presentation.create!(author: users(:admin), title: "Night in Kentucky", category: "American Whiskey",
      difficulty: "Beginner", price: 17.99, content: "A private script")
    @deck.tag_names = "bourbon, barrelproof"
    @deck.presentation_bottles.create!(bottle: bottles(:eagle_rare))
    @deck.presentation_bottles.create!(name: "Hollis’s Buffalo Blend")
    @deck.update_column(:published, true)
  end

  test "find a deck by a linked bottle, distillery, written pour, tag or topic without duplicate cards" do
    [ "eagle rare", "Buffalo Trace", "Hollis's", "barrelproof", "Buffalo" ].each do |term|
      get presentations_path(search: term)
      assert_response :success
      assert_select "article h2", text: @deck.title, count: 1
    end
    get presentations_path(category: "Bourbon", pick: "first")
    assert_select "article h2", text: @deck.title
    get presentations_path(search: "private script")
    assert_select "article", count: 0
    assert_select "a", text: "Clear all filters"
    @deck.update_column(:published, false)
    get presentations_path(search: "Hollis")
    assert_select "article h2", text: @deck.title, count: 0
  end

  test "short lineups, ordering, and purchases are scoped independently" do
    other = Presentation.create!(author: users(:admin), title: "Kentucky evening", price: 19.99, content: "Hosting")
    4.times { |i| other.presentation_bottles.create!(name: "Bottle #{i}") }
    other.update_column(:published, true)
    get presentations_path(search: "Kentucky", sort: "fewest")
    names = css_select("article h2").map { |node| node.text.strip }
    assert_operator names.index(@deck.title), :<, names.index(other.title)
    get presentations_path(search: "Kentucky", pick: "short")
    assert_select "article h2", text: @deck.title
    assert_select "article h2", text: other.title, count: 0
    user = users(:jane)
    user.user_presentations.create!(presentation: other, purchase_type: "direct", purchased_at: Time.current, purchase_price: 19.99)
    sign_in user
    get presentations_path(pick: "owned")
    assert_select "article h2", text: @deck.title, count: 0
    assert_select "article h2", text: other.title
  end
end
