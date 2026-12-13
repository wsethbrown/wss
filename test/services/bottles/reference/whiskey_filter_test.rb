require "test_helper"

class Bottles::Reference::WhiskeyFilterTest < ActiveSupport::TestCase
  F = Bottles::Reference::WhiskeyFilter

  test "says how a name declares itself a whiskey" do
    assert_equal :whiskey, F.keyword("GLENDALOUGH POT STILL IRISH WHISKEY")
    assert_equal :whiskey, F.keyword("ABERLOUR 16 YEAR OLD SCOTCH WHISKY")
    assert_equal :kind, F.keyword("BLACK DIRT RYE")
    assert_equal :kind, F.keyword("CREAG ISLE 30 YR ISLAY SINGLE MALT")
    assert_nil F.keyword("BENTLEY'S BUTTERSCOTCH")
    assert_nil F.keyword("TITO'S HANDMADE")
    assert_nil F.keyword("BEATBOX BEVERAGES BLUEBERRY LEMONADE MALT 11.10%")
    assert_nil F.keyword("ROBERT MONDAVI BOURBON BARREL CABERNET")
  end

  test "rules out flavored whiskey, liqueurs, mixed drinks and other drinks" do
    [ "HENDERSON PEACH FLAVORED WHISKEY", "BUFFALO TRACE DISTILLERY BOURBON CREAM", "JIM BEAM BOURBON AND COLA",
      "GOOSE ISLAND BOURBON COUNTY BRAND 2 YEAR RESERVE STOUT", "JOSH CELLARS RESERVE ZINFANDEL BOURBON BARREL AGED",
      "CROWN ROYAL WHISKY LEMONADE", "JACK DANIEL'S TENN. FIRE", "MIDNIGHT MOON APPLE PIE", "SOUTHERN COMFORT 100",
      "JIM BEAM RED STAG", "OLE SMOKY ESPRESSO WHISKEY 30%", "BOARDWALK FLAVORED MALT BEVERAGE 8.00%",
      "PLANTATION RUM RYE WHISKEY CASK" ].each do |name|
      assert_equal "flavored, mixed or another drink", F.excluded(name), name
    end
  end

  test "rules out gift sets and multi-packs" do
    [ "KNOB CREEK RYE W/GLASSES", "CALUMET FARM 10YR VAP", "GLENMORANGIE TASTER 100ML 3 PACK", "FOUR ROSES S/B 2026 GIFT",
      "WOODINVILLE TRIAL PACK 4X200ML" ].each do |name|
      assert_equal "a gift set or multi-pack", F.excluded(name), name
    end
  end

  test "a cask finish that names another drink is still a whiskey" do
    [ "TULLAMORE DEW XO RUM CASK", "BASIL HAYDEN COGNAC CASK RESERVE", "TRAILS END 8 YEAR APPLE BRANDY BARREL FINISHED".sub("APPLE ", ""),
      "BRANCH POINT STOUT CASK OREGON WHISKEY", "FOUR ROSES SINGLE BARREL BOURBON OBSF 50%", "MICHTER'S US 1 SOUR MASH WHISKEY" ].each do |name|
      assert_nil F.excluded(name), name
    end
  end

  test "a brand is two plain words, neither a general one" do
    assert_equal "EAGLE RARE", F.brand_prefix("EAGLE RARE 17YR OLD")
    assert_equal "MAKER'S MARK", F.brand_prefix("MAKER’S MARK 46")
    assert_nil F.brand_prefix("LAGAVULIN 16 YEAR")
    assert_nil F.brand_prefix("STRAIGHT EDGE BOURBON")
    assert_nil F.brand_prefix("PENDLETON")
  end

  test "reads age, proof and style from a name" do
    assert_equal 17, F.age("EAGLE RARE 17YR OLD")
    assert_equal 8, F.age("WOODINVILLE STRAIGHT RYE AGED 8 YEARS - SAP 1114393")
    assert_nil F.age("OLD FORESTER 1920")
    assert_equal 115.2, F.proof("MICHTER’S CELEBRATION SOUR MASH WHISKEY 115.2PF")
    assert_equal 91, F.proof("CHATTANOOGA WHISKEY STRAIGHT BOURBON WHISKEY 91 PROOF")
    assert_equal 100, F.proof("FOUR ROSES SINGLE BARREL BOURBON OBSF 50%")
    assert_equal 110.8, F.proof("MAKER'S MARK 46 CASK STRENGTH 110.8")
    assert_nil F.proof("MAKER'S MARK 46")
    assert_nil F.proof("OLD FORESTER 1920")
    assert_equal "Bourbon", F.style("REBEL 100 PROOF KSBW")
    assert_equal "Rye", F.style("BLACK DIRT RYE")
    assert_equal "Bourbon", F.style("1792 HIGH RYE BOURBON")
    assert_equal "Single Malt Scotch", F.style("MACALLAN SHERRY OAK 12 YEAR SINGLE MALT", category: "SCOTCH")
    assert_equal "Scotch", F.style("LAGAVULIN 16 YEAR", category: "SCOTCH")
    assert_equal "Irish", F.style("JAMESON", category: "IRISH")
    assert_equal "Japanese", F.style("NIKKA DAYS", category: "OTHER IMPORTED WHISKY", country: "Japan")
    assert_nil F.style("FIGHTING COCK", category: "DOMESTIC WHISKEY")
    assert_nil F.style("JOHNNIE WALKER BLACK")
  end
end
