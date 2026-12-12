require "test_helper"

class BottleTest < ActiveSupport::TestCase
  test "requires a name" do
    bottle = Bottle.new(name: "")
    assert_not bottle.valid?
    assert_includes bottle.errors[:name], "can't be blank"
  end

  test "generates a slug from name and distillery" do
    bottle = Bottle.create!(name: "Eagle Rare 10", distillery: "Buffalo Trace")
    assert_equal "eagle-rare-10-buffalo-trace", bottle.slug
    assert_equal bottle.slug, bottle.to_param
  end

  test "deduplicates slugs with a numeric suffix" do
    Bottle.create!(name: "Lagavulin 16")
    second = Bottle.create!(name: "Lagavulin 16")
    assert_equal "lagavulin-16-2", second.slug
  end

  test "updating name or distillery after creation does not regenerate the slug" do
    bottle = bottles(:eagle_rare)
    original_slug = bottle.slug
    bottle.update!(name: "Eagle Rare Renamed", distillery: "New Distillery Co")
    assert_equal original_slug, bottle.slug
  end

  test "search matches name and distillery case-insensitively" do
    eagle = bottles(:eagle_rare)
    assert_includes Bottle.search("eagle"), eagle
    assert_includes Bottle.search("BUFFALO"), eagle
    assert_not_includes Bottle.search("laphroaig"), eagle
  end

  test "display_name combines name and distillery" do
    assert_equal "Eagle Rare 10, Buffalo Trace", bottles(:eagle_rare).display_name
    assert_equal "Housemade Amaro", Bottle.new(name: "Housemade Amaro").display_name
  end
end

class BottlePriceSummaryTest < ActiveSupport::TestCase
  test "price summary: nil, median when thin, IQR when 4+" do
    bottle = bottles(:lagavulin)
    assert_nil bottle.price_summary

    r1 = Review.create!(user: users(:jane), bottle: bottle, rating: 4.0, price_paid: 90)
    assert_equal({ median: 90.0, count: 1 }, bottle.price_summary)

    Review.create!(user: users(:john), bottle: bottle, rating: 4.0, price_paid: 70)
    Review.create!(user: users(:seth), bottle: bottle, rating: 4.0, price_paid: 80)
    Review.create!(user: users(:admin), bottle: bottle, rating: 4.0, price_paid: 300) # the airport bottle
    summary = bottle.price_summary
    assert_equal 4, summary[:count]
    assert_in_delta 77.5, summary[:low], 0.01
    assert_in_delta 142.5, summary[:high], 0.01 # IQR blunts but includes the outlier's pull
  end

  # Distillery and region overlap constantly in real entries, usually only
  # partly, and joining them blindly printed the place twice on deck pages.
  test "origin_line drops parts the distillery already names" do
    bottle = Bottle.new(distillery: "Hikari Distillery (Hikari Shuzo), Fukuoka, Kyushu",
                        region: "Japan, Fukuoka, Kyushu")
    assert_equal "Hikari Distillery (Hikari Shuzo), Fukuoka, Kyushu, Japan", bottle.origin_line
  end

  test "origin_line keeps distinct parts and survives blanks" do
    assert_equal "Buffalo Trace, Kentucky",
                 Bottle.new(distillery: "Buffalo Trace", region: "Kentucky").origin_line
    assert_equal "Speyside", Bottle.new(region: "Speyside").origin_line
    assert_equal "Ardbeg", Bottle.new(distillery: "Ardbeg").origin_line
    assert_equal "", Bottle.new.origin_line
  end

  test "origin_line matching ignores case" do
    assert_equal "Buffalo Trace, Kentucky",
                 Bottle.new(distillery: "Buffalo Trace, Kentucky", region: "KENTUCKY").origin_line
  end
end

class BottleMatchTest < ActiveSupport::TestCase
  def bardstown
    @bardstown ||= Bottle.create!(name: "Bardstown Bourbon Company Collaborative Series Silver Oak")
  end

  test "the key follows the name and distillery on save" do
    bottle = Bottle.create!(name: "Redbreast 12 Year Old", distillery: "Midleton Distillery")
    assert_equal "redbreast 12 midleton", bottle.name_key
    bottle.update!(name: "Redbreast 15")
    assert_equal "redbreast 15 midleton", bottle.name_key
  end

  test "a few of a long name's words find it" do
    bardstown
    match = Bottle.match("bardstown silver oak").first
    assert_equal bardstown, match.bottle
    assert_equal :likely, match.relation
    assert_equal bardstown, Bottle.match("bardstwon silver oak").first.bottle, "a typo still finds it"
  end

  test "the same name written another way is the same bottle" do
    match = Bottle.match("Eagle Rare 10 Year Old").first
    assert_equal bottles(:eagle_rare), match.bottle
    assert match.same?
    assert Bottle.match("eagle rare 10 yr", distillery: "Buffalo Trace Distillery").first.same?
  end

  test "a different age is offered as similar, below a clean match, never as the same" do
    seventeen = Bottle.create!(name: "Eagle Rare 17", distillery: "Buffalo Trace")
    matches = Bottle.match("Eagle Rare 10")
    assert_equal bottles(:eagle_rare), matches.first.bottle
    other = matches.find { |m| m.bottle == seventeen }
    assert_equal :similar, other.relation
    assert_equal :hard, other.conflict
    assert other.score < matches.first.score
  end

  test "cask strength on one side only is similar, not the same" do
    Bottle.create!(name: "Redbreast 12 Cask Strength")
    match = Bottle.match("Redbreast 12").first
    assert_equal :similar, match.relation
    assert_equal :soft, match.conflict
  end

  test "an alias matches like the name" do
    BottleAlias.create!(bottle: bottles(:lagavulin), name: "Laga 16", source: "admin")
    match = Bottle.match("laga 16").first
    assert_equal bottles(:lagavulin), match.bottle
    assert match.same?
  end

  test "unrelated bottles are not candidates" do
    assert_empty Bottle.match("Glenfiddich 12")
    assert_empty Bottle.match("")
    assert_empty Bottle.match("the whiskey")
  end

  test "search mode finds a bottle from the start of a word and by distillery" do
    assert_includes Bottle.match("lagav", search: true).map(&:bottle), bottles(:lagavulin)
    assert_includes Bottle.match("buffalo", search: true).map(&:bottle), bottles(:eagle_rare)
    assert_includes Bottle.search("four roses small"), bottles(:four_roses_sb)
  end

  test "match runs two queries however many bottles match" do
    counts = [ 3, 30 ].map do |n|
      n.times { |i| Bottle.create!(name: "Glen Example #{n}-#{i} Sherry Cask") }
      queries = 0
      counter = ->(*, payload) { queries += 1 unless payload[:name].in?(%w[SCHEMA TRANSACTION]) }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { Bottle.match("glen example sherry", limit: 10) }
      queries
    end
    assert_equal [ 2, 2 ], counts
  end

  test "a new slug never reuses one that redirects" do
    BottleSlugRedirect.create!(slug: "old-crow", bottle: bottles(:lagavulin))
    assert_equal "old-crow-2", Bottle.create!(name: "Old Crow").slug
  end
end
