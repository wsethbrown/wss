require "test_helper"

class Bottles::DuplicatePairsTest < ActiveSupport::TestCase
  test "lists likely duplicates and leaves variants out" do
    long = Bottle.create!(name: "Bardstown Bourbon Company Collaborative Series Silver Oak")
    short = Bottle.create!(name: "Bardstown Silver Oak")
    Bottle.create!(name: "Eagle Rare 17", distillery: "Buffalo Trace")   # a variant of the fixture's 10
    Bottle.create!(name: "Lagavulin 16 Year Old")                        # the fixture's Lagavulin 16 again

    pairs = Bottles::DuplicatePairs.call.map { |pair| [ pair.first.name, pair.second.name ].sort }
    assert_includes pairs, [ long.name, short.name ].sort
    assert_includes pairs, [ "Lagavulin 16", "Lagavulin 16 Year Old" ]
    assert_not_includes pairs.flatten, "Eagle Rare 17"
  end

  test "an identical pair ranks first and the list is capped" do
    Bottle.create!(name: "Ardbeg Ten", distillery: "Ardbeg")
    Bottle.create!(name: "GlenDronach 12 Year Old", distillery: "GlenDronach")
    pairs = Bottles::DuplicatePairs.call(limit: 1)
    assert_equal 1, pairs.size
    assert_equal :same, pairs.first.relation
  end
end
