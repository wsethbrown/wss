require "test_helper"

class Bottles::NameKeyTest < ActiveSupport::TestCase
  def key(name, distillery = nil) = Bottles::NameKey.key(name, distillery)
  def relation(a, b) = Bottles::NameKey.compare(key(a), key(b)).relation

  test "lowercases, strips accents and punctuation, collapses whitespace" do
    assert_equal "glenmorangie quinta ruban", key("  Glenmorangie   Quinta Rubán! ")
    assert_equal "makers mark 46", key("Maker's Mark 46")
    assert_equal "makers mark 46", key("Maker’s Mark 46")
  end

  test "ages written any way come out as the bare number" do
    %w[10 10yr 10yo 10y].each { |age| assert_equal "eagle rare 10", key("Eagle Rare #{age}") }
    [ "10 Year Old", "10 Years Old", "10 Year", "10-Year-Old", "10 yr.", "10 Y.O.", "Ten Year Old" ].each do |age|
      assert_equal "eagle rare 10", key("Eagle Rare #{age}"), age
    end
  end

  test "old stays when it is part of the name" do
    assert_equal "old forester 1920", key("Old Forester 1920")
    assert_equal "very old barton", key("Very Old Barton")
  end

  test "bottled in bond, proof and strength wording each reduce to one token" do
    assert_equal key("Old Grand-Dad BiB"), key("Old Grand Dad Bottled-in-Bond")
    assert_equal key("Old Grand-Dad Bonded"), key("Old Grand Dad Bottled in Bond")
    assert_equal "wild turkey 101", key("Wild Turkey 101 Proof")
    assert_equal key("Bookers 62.5%"), key("Booker's 125 proof")
    assert_equal key("Makers Mark Cask Strength"), key("Maker's Mark Barrel Proof")
    assert_equal "four roses singlebarrel", key("Four Roses Single Barrel")
    assert_equal "four roses smallbatch", key("Four Roses Small Batch")
  end

  test "and, ampersand and filler words drop out" do
    assert_equal key("Smith and Cross"), key("Smith & Cross")
    assert_equal "bardstown collaborative silver oak",
                 key("Bardstown Bourbon Company Collaborative Series Silver Oak")
    assert_equal "nikka from barrel", key("Nikka From the Barrel")
    assert_equal "nikka from barrel", key("Nikka From The Barrel Japanese Whisky")
  end

  test "style wording drops, with a region only when it leads into the style" do
    assert_equal "ardbeg uigeadail", key("ardbeg uigeadail islay single malt scotch whisky")
    assert_equal "ardbeg uigeadail", key("Ardbeg Uigeadail")
    assert_equal "wild turkey kentucky spirit", key("Wild Turkey Kentucky Spirit")
    assert_equal "george dickel 12", key("George Dickel No. 12 Tennessee Whisky")
    assert_equal "redbreast 12 potstill", key("Redbreast 12 Year Old Single Pot Still Irish Whiskey")
    assert_equal "crown royal", key("Crown Royal Canadian Whisky")
  end

  test "words that tell products apart are kept" do
    assert_equal "bulleit rye", key("Bulleit Rye Whiskey")
    assert_equal "bulleit", key("Bulleit Bourbon")
    assert_equal "nikka coffey grain", key("Nikka Coffey Grain Whisky")
    assert_equal "nikka coffey malt", key("Nikka Coffey Malt Whisky")
    assert_equal "lagavulin distillersedition", key("Lagavulin Distillers Edition")
    assert_equal "elijah craig caskstrength c923", key("Elijah Craig Barrel Proof Batch C923")
  end

  test "the distillery joins the key once" do
    assert_equal "eagle rare 10 buffalo trace", key("Eagle Rare 10", "Buffalo Trace")
    assert_equal "lagavulin 16", key("Lagavulin 16", "Lagavulin Distillery")
    assert_equal "", key(nil, nil)
  end

  test "pairs that are the same bottle" do
    assert_equal :same, relation("Eagle Rare 10", "Eagle Rare 10 Year Old")
    assert_equal :same, relation("Ardbeg Uigeadail", "ardbeg uigeadail islay single malt scotch whisky")
    assert_equal :same, relation("Nikka From the Barrel", "nikka from the barrel")
    assert_equal :same, relation("Redbreast 12", "Redbreast 12 yr Irish Whiskey")
    assert_equal :same, relation("Hibiki Harmony", "HIBIKI  harmony")
  end

  test "the Bardstown pair is a likely match with nothing in conflict" do
    full = key("Bardstown Bourbon Company Collaborative Series Silver Oak")
    short = key("bardstown silver oak")
    result = Bottles::NameKey.compare(short, full)
    assert_equal :likely, result.relation
    assert_equal :none, result.conflict
    assert_in_delta 1.0, result.coverage, 0.001
  end

  test "pairs that are different products are similar at most, never the same" do
    [
      [ "Eagle Rare 10", "Eagle Rare 17" ],
      [ "Lagavulin 16", "Lagavulin 8" ],
      [ "Redbreast 12", "Redbreast 12 Cask Strength" ],
      [ "Elijah Craig Small Batch", "Elijah Craig Barrel Proof" ],
      [ "Wild Turkey 101", "Wild Turkey 101 Rye" ],
      [ "Glenfiddich 12", "Glenfiddich 15 Solera" ],
      [ "Yamazaki 12", "Yamazaki 18" ],
      [ "Jameson", "Jameson Black Barrel" ]
    ].each do |a, b|
      assert_includes [ :similar, :different ], relation(a, b), "#{a} / #{b}"
      assert_includes [ :similar, :different ], relation(b, a), "#{b} / #{a}"
    end
  end

  test "a hard conflict scores below a soft one, and both below a clean match" do
    clean = Bottles::NameKey.compare(key("bardstown silver oak"), key("Bardstown Collaborative Series Silver Oak"))
    soft = Bottles::NameKey.compare(key("Redbreast 12"), key("Redbreast 12 Cask Strength"))
    hard = Bottles::NameKey.compare(key("Eagle Rare 10"), key("Eagle Rare 17"))
    assert_equal :soft, soft.conflict
    assert_equal :hard, hard.conflict
    assert clean.score > soft.score
    assert soft.score > hard.score
  end

  test "unrelated names are different" do
    assert_equal :different, relation("Glenfiddich 12", "Glenlivet 12")
    assert_equal :different, relation("Eagle Rare 10", "Lagavulin 16")
  end

  test "a typo or an unfinished last word still matches its token" do
    assert_equal :likely, relation("bardstwon silver oak", "Bardstown Collaborative Series Silver Oak")
    result = Bottles::NameKey.compare(key("lagav"), key("Lagavulin 16"), prefix: true)
    assert_in_delta 1.0, result.coverage, 0.001
    assert_equal 0.0, Bottles::NameKey.compare(key("10"), key("Wild Turkey 101"), prefix: true).coverage
  end
end
