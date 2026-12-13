require "test_helper"

# The hidden reference list on the add-a-bottle form: "fill in" suggestions as
# JSON for the form's Stimulus controller, and what never happens with them.
class Bottles::ReferenceSuggestionsTest < ActionDispatch::IntegrationTest
  setup do
    sign_in users(:john)
    reference("Talisker Single Malt 16 Year", ref: "1", style: "Single Malt Scotch", age: 16, proof: 86, size_ml: 750)
    reference("Talisker 8 Year", ref: "2", style: "Scotch", age: 8, proof: 96, size_ml: 750)
    reference("Talisker Distillers Edition", ref: "3", style: "Scotch", proof: 86)
    reference("Talisker Offerman Edition 11 Year", ref: "4", age: 11)
    reference("Peerless Small Batch Straight Bourbon Whiskey", ref: "5", source: "ct", style: "Bourbon",
              producer: "Kentucky Peerless Distilling Company LLC")
    reference("Noah's Mill Straight Bourbon Whiskey", ref: "6", source: "ct", producer: "Michael Skurnik Wines Inc")
  end

  def reference(name, ref:, source: "or", **attrs)
    ReferenceBottle.create!(name: name, raw_name: name.upcase, source: source, source_ref: ref, **attrs)
  end

  def suggestions(q, **params)
    get reference_bottles_path, params: { q: q, **params }, as: :json
    assert_response :success
    response.parsed_body
  end

  test "signed-out visitors get nothing" do
    sign_out users(:john)
    get reference_bottles_path, params: { q: "talisker" }, as: :json
    assert_response :unauthorized
    assert_no_match(/Talisker/, response.body)
  end

  test "offers up to three reference names with what fills the form" do
    rows = suggestions("talisker")
    assert_equal 3, rows.size

    best = suggestions("talisker 16").first
    assert_equal "Talisker Single Malt 16 Year", best["name"]
    assert_equal "Single Malt Scotch", best["style"]
    assert_equal "43.0", best["abv"].to_s
    assert_equal "Single Malt Scotch, 16 year, 43% ABV", best["detail"]
    assert_nil best["distillery"]
  end

  test "different ages are separate suggestions" do
    names = suggestions("talisker").map { |row| row["name"] }
    assert_equal names.uniq, names
    assert_includes suggestions("talisker 8").map { |row| row["name"] }, "Talisker 8 Year"
  end

  test "a distillery is offered only when the producer is one by name" do
    assert_equal "Kentucky Peerless Distilling Company LLC", suggestions("peerless small batch").first["distillery"]
    assert_nil suggestions("noahs mill").first["distillery"]
  end

  test "never names the list a suggestion came from, or its own ids" do
    body = suggestions("talisker").to_json + suggestions("noahs mill").to_json
    assert_no_match(/oregon|connecticut|"source|source_ref|sources|LBD\.|Skurnik|producer|raw_name/i, body)
    assert_equal %w[abv detail distillery name style], suggestions("talisker").first.keys.sort
  end

  test "nothing is offered when the catalog already has the bottle" do
    Bottle.create!(name: "Talisker 16", distillery: "Talisker")
    assert_empty suggestions("talisker 16")
    assert_empty suggestions("Talisker 16 Year Old")
  end

  test "a reference name the catalog already has is not offered beside the others" do
    Bottle.create!(name: "Talisker 16")
    names = suggestions("talisker").map { |row| row["name"] }
    assert_not_includes names, "Talisker Single Malt 16 Year"
    assert_includes names, "Talisker 8 Year"
  end

  test "short or empty input offers nothing" do
    assert_empty suggestions("la")
    assert_empty suggestions("")
  end

  test "takes the same three queries however many reference rows match" do
    reference("Talisker Storm", ref: "storm") # a write, so the query cache starts empty both times
    one = count_queries { suggestions("talisker") }
    40.times { |i| reference("Talisker Special Release #{i + 2000}", ref: "extra-#{i}") }
    many = count_queries { suggestions("talisker") }
    assert_equal one, many
    assert_operator many, :<=, 3, "the catalog check (two at most) and the reference list (one)"
  end

  test "is rate limited per member" do
    RateLimitStore.enable_for_test!
    BottlesController::REFERENCE_LIMIT.times { suggestions("talisker") }
    get reference_bottles_path, params: { q: "talisker" }, as: :json
    assert_response :too_many_requests

    sign_out users(:john)
    sign_in users(:jane)
    suggestions("talisker")
  ensure
    RateLimitStore.disable_for_test!
  end

  # ---- What the list must never become --------------------------------------

  test "reference names are not bottles: not in search, the tasting record or the sitemap" do
    get search_bottles_path, params: { q: "talisker" }, as: :json
    assert_empty response.parsed_body

    get search_reviews_path, params: { q: "talisker" }, as: :json
    assert_no_match(/Talisker/, response.body)

    get reviews_path, params: { q: "talisker" }
    assert_no_match(/Talisker/, response.body)

    get "/sitemap.xml"
    assert_no_match(/talisker/i, response.body)

    get "/bottles/talisker-8-year"
    assert_response :not_found
  end

  test "the add-a-bottle form carries the suggestion hooks and no suggestion in its HTML" do
    get new_bottle_path(name: "talisker")
    assert_response :success
    assert_select "form[data-controller~='reference-fill'][data-reference-fill-url-value='#{reference_bottles_path}']"
    assert_select "[data-reference-fill-target='panel'].hidden"
    assert_select "input[data-reference-fill-target='name']"
    assert_no_match(/Talisker 8 Year/, response.body)
    assert_select "main script", false, "no inline script"
  end

  test "a bottle made from a suggestion is an ordinary member bottle that passes the duplicate check" do
    assert_difference -> { Bottle.count }, 1 do
      post bottles_path, params: { reference_fill: "1",
                                   bottle: { name: "Talisker 8 Year", style: "Scotch", abv: "48.0" } }
    end
    bottle = Bottle.order(:id).last
    assert_nil bottle.source
    assert_equal users(:john), bottle.created_by
    assert_equal 48, bottle.abv

    assert_no_difference -> { Bottle.count } do
      post bottles_path, params: { reference_fill: "1", bottle: { name: "Talisker 8 Year" } }
    end
    assert_response :unprocessable_entity
    assert_select "#near-matches-heading", "Did you mean one of these?"
  end

  private

  def count_queries(&block)
    count = 0
    # The session's own user lookup is not part of the endpoint's work.
    counter = ->(*, payload) { count += 1 unless payload[:name].in?([ "SCHEMA", "TRANSACTION", "User Load" ]) || payload[:cached] }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &block)
    count
  end
end
