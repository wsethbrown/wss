require "test_helper"

class Bottles::Reference::NameCleanerTest < ActiveSupport::TestCase
  def clean(raw) = Bottles::Reference::NameCleaner.clean(raw)

  test "title-cases a plain upper-case name" do
    assert_equal "Chicken Cock Small Batch Kentucky Straight Bourbon Whiskey",
                 clean("CHICKEN COCK SMALL BATCH KENTUCKY STRAIGHT BOURBON WHISKEY")
    assert_equal "Buffalo Trace", clean("  BUFFALO   TRACE ")
  end

  test "keeps apostrophes and possessives" do
    assert_equal "Jack Daniel's Single Barrel", clean("JACK DANIEL'S SINGLE BARREL")
    assert_equal "Michter's Celebration Sour Mash Whiskey 115.2 Proof", clean("MICHTER’S CELEBRATION SOUR MASH WHISKEY 115.2PF")
    assert_equal "O'Driscolls Irish Whiskey", clean("O' DRISCOLLS IRISH WHISKEY")
    assert_equal "Glenmorangie Nectar d'Or Sauternes Cask", clean("GLENMORANGIE NECTAR D'OR SAUTERNES CASK")
  end

  test "Mc and known Mac names get their inner capital, other Mac words do not" do
    assert_equal "Henry McKenna", clean("HENRY MCKENNA")
    assert_equal "McConnells' Old Irish Whisky", clean("MCCONNELLS' OLD IRISH WHISKY")
    assert_equal "Clan MacGregor", clean("CLAN MACGREGOR")
    assert_equal "MacNaughtons", clean("MACNAUGHTONS")
    assert_equal "Macallan Sherry Oak 12 Year", clean("MACALLAN SHERRY OAK 12 YEAR")
  end

  test "ages read as N Year however the trade wrote them" do
    assert_equal "Eagle Rare 17 Year Old", clean("EAGLE RARE 17YR OLD")
    assert_equal "Calumet Farm 10 Year", clean("CALUMET FARM 10YR")
    assert_equal "Joseph Magnus Rye Whiskey 10 Year", clean("JOSEPH MAGNUS RYE WHISKEY 10 YEAR")
    assert_equal "Speyburn 10 Year", clean("SPEYBURN 10 YRS")
    assert_equal "Widow Jane Single Batch Select 10 Year", clean("WIDOW JANE SINGLE BATCH SELECT 10 YO")
  end

  test "keeps trade marks that are written in capitals" do
    assert_equal "Calumet Farm BIB", clean("CALUMET FARM BIB")
    assert_equal "Tullamore Dew XO Rum Cask", clean("TULLAMORE DEW XO RUM CASK")
    assert_equal "Lux Row Small Batch PX Sherry Finish", clean("LUX ROW SMALL BATCH PX SHERRY FINISH")
    assert_equal "E.H. Taylor Jr", clean("E.H. TAYLOR JR")
    assert_equal "Four Roses Single Barrel OESQ Bourbon 50", clean("FOUR ROSES SINGLE BARREL OESQ BOURBON 50")
    assert_equal "Nulu Rye Whiskey High Proof R104 Universal", clean("NULU RYE WHISKEY HIGH PROOF R104 UNIVERSAL")
    assert_equal "Heaven Hill Heritage Collection 19 Year 4th Ed", clean("HEAVEN HILL HERITAGE COLLECTION 19Y 4TH ED")
  end

  test "initials stay capitals, short titles do not" do
    assert_equal "JP Wiser's Triple Barrel Rye 90", clean("JP WISER'S TRIPLE BARREL RYE 90")
    assert_equal "Great King St \"Glasgow Blend\" Scotch Whisky", clean('GREAT KING ST "GLASGOW BLEND" SCOTCH WHISKY')
    assert_equal "Very Olde St. Nick", clean("VERY OLDE ST. NICK")
  end

  test "spells out the abbreviations the lists use" do
    assert_equal "Rebel 100 Proof Kentucky Straight Bourbon Whiskey", clean("REBEL 100 PROOF KSBW")
    assert_equal "Bull Run Barrel Strength Bourbon", clean("BULL RUN BARREL STRENGTH BRBN")
    assert_equal "Calumet Farm Single Barrel", clean("CALUMET FARM S/B")
    assert_equal "Ardbeg Corryvreckan Single Malt Scotch Whisky", clean("ARDBEG CORRYVRECKAN SMSW")
    assert_equal "Jack Daniel's Tennessee Whiskey", clean("JACK DANIEL'S TENN. WHISKEY")
  end

  test "strips size, pack and stock-keeping text" do
    assert_equal "Knob Creek", clean("KNOB CREEK 375ML")
    assert_equal "Old Forester", clean("OLD FORESTER 750 ML")
    assert_equal "Jim Beam", clean("JIM BEAM 1.75L")
    assert_equal "Woodinville Straight Rye Aged 8 Years", clean("WOODINVILLE STRAIGHT RYE AGED 8 YEARS - SAP 1114393")
    assert_equal "Balcones Rye Single Barrel", clean("BALCONES RYE SINGLE BARREL (BARREL ONLY)")
    assert_equal "Nikka Yoichi Single Malt Whiskey", clean("NIKKA YOICHI SINGLE MALT WHISKEY (NAS)")
    assert_equal "Bonanza Kentucky Bourbon Whiskey", clean("BONANZA KENTUCKY BOURBON WHISKEY (0502)")
    assert_equal "Knob Creek 12 Year Cask Strength", clean("KNOB CREEK 12 YEAR CASK STRENGTH LTO")
  end

  test "a trailing (THE) moves to the front" do
    assert_equal "The Dalmore Cigar Malt Reserve", clean("DALMORE CIGAR MALT RESERVE (THE)")
  end

  test "small joining words are lower case except at the start" do
    assert_equal "Heaven Hill Grain to Glass", clean("HEAVEN HILL GRAIN TO GLASS")
    assert_equal "The Glenlivet 12 Year", clean("THE GLENLIVET 12 YEAR")
    assert_equal "New Riff Bottled in Bond Bourbon", clean("NEW RIFF BOTTLED IN BOND BOURBON")
  end

  test "never adds a word that was not in the name" do
    raw = "PENELOPE ARCHITECT BOURBON PRIVATE BARREL"
    assert_equal raw.split.sort, clean(raw).upcase.split.sort
  end

  test "blank in, blank out" do
    assert_equal "", clean(nil)
    assert_equal "", clean("   ")
  end
end
