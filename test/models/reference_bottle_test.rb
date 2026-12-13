require "test_helper"

class ReferenceBottleTest < ActiveSupport::TestCase
  def add(name, source: "or", ref: nil, **attrs)
    ReferenceBottle.create!(name: name, raw_name: name.upcase, source: source,
                            source_ref: ref || "#{source}-#{name.parameterize}-#{attrs[:size_ml]}", **attrs)
  end

  test "stores the same comparison key the catalog uses" do
    row = add("Eagle Rare 10 Year Kentucky Straight Bourbon Whiskey")
    assert_equal Bottles::NameKey.key("Eagle Rare 10"), row.name_key
  end

  test "a few typed words find a long official name" do
    add("Bardstown Bourbon Company Collaborative Series Silver Oak", proof: 108)
    add("Silver Oak Cellars Cabernet") # never imported, but must not outrank
    add("Old Forester 1920")

    names = ReferenceBottle.suggest("bardstown silver oak").map(&:name)
    assert_equal "Bardstown Bourbon Company Collaborative Series Silver Oak", names.first
    assert_not_includes names, "Old Forester 1920"
  end

  test "a name that still holds an unreadable trade code is never suggested" do
    add("Knob Creek Lhsh")
    add("Knob Creek Small Batch")
    assert_equal [ "Knob Creek Small Batch" ], ReferenceBottle.suggest("knob creek").map(&:name)
    assert_empty ReferenceBottle.suggest("knob creek lhsh", search: false).map(&:name) - [ "Knob Creek Small Batch" ]
  end

  test "a typo still finds the bottle" do
    add("Lagavulin 16 Year")
    assert_equal [ "Lagavulin 16 Year" ], ReferenceBottle.suggest("lagavullin 16").map(&:name)
  end

  test "different ages and proofs are separate suggestions" do
    add("Knob Creek 9 Year", age: 9, proof: 100)
    add("Knob Creek 12 Year", age: 12, proof: 100)
    add("Knob Creek 18 Year", age: 18, proof: 100)

    assert_equal [ "Knob Creek 12 Year", "Knob Creek 18 Year", "Knob Creek 9 Year" ],
                 ReferenceBottle.suggest("knob creek").map(&:name).sort
    assert_equal "Knob Creek 12 Year", ReferenceBottle.suggest("knob creek 12").first.name
  end

  test "the same product in several sizes and in both lists is offered once, with every fact known" do
    add("Buffalo Trace", size_ml: 1750, proof: 90, style: "Bourbon")
    add("Buffalo Trace", size_ml: 750, proof: 90, style: "Bourbon")
    add("Buffalo Trace", source: "ct", producer: "Sazerac Co Inc")

    suggestions = ReferenceBottle.suggest("buffalo trace")
    assert_equal 1, suggestions.size
    suggestion = suggestions.first
    assert_equal 90, suggestion.proof
    assert_equal 45.0, suggestion.abv
    assert_equal "Bourbon", suggestion.style
    assert_equal "Sazerac Co Inc", suggestion.producer
    assert_equal %w[ct or], suggestion.sources.sort
  end

  test "the same words in another order are the same product" do
    add("Jack Daniel's Rye Barrel Proof Single Barrel", proof: 132.5)
    add("Jack Daniels Single Barrel Barrel Proof Rye", source: "ct")
    assert_equal 1, ReferenceBottle.suggest("jack daniels single barrel barrel proof rye").size
  end

  test "the same name at two proofs stays two suggestions" do
    add("Elijah Craig Private Barrel", proof: 94, ref: "a")
    add("Elijah Craig Private Barrel", proof: 125, ref: "b")
    assert_equal [ 94, 125 ], ReferenceBottle.suggest("elijah craig private barrel").map(&:proof).sort
  end

  test "only a producer that is a distillery by name is offered as the distillery" do
    assert_nil ReferenceBottle::Suggestion.new(producer: "Park Street Imports, LLC").distillery
    assert_equal "Kentucky Peerless Distilling Company LLC",
                 ReferenceBottle::Suggestion.new(producer: "Kentucky Peerless Distilling Company LLC").distillery
  end

  test "suggesting takes one query however many rows match" do
    30.times { |i| add("Glen Example #{i + 10} Year", age: i + 10) }
    queries = count_queries { ReferenceBottle.suggest("glen example") }
    assert_equal 1, queries
  end

  test "nothing typed, nothing suggested" do
    add("Buffalo Trace")
    assert_empty ReferenceBottle.suggest("")
    assert_empty ReferenceBottle.suggest("whiskey")
  end

  private

  def count_queries(&block)
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name].in?(%w[SCHEMA TRANSACTION]) || payload[:cached] }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &block)
    count
  end
end
