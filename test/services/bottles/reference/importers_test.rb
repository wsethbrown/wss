require "test_helper"

# The importers against rows captured from the real endpoints (trimmed), fed
# through a stand-in client. Nothing here touches the network.
class Bottles::Reference::ImportersTest < ActiveSupport::TestCase
  # Answers like Bottles::Reference::Socrata, from fixture rows.
  class FakeClient
    attr_reader :calls

    def initialize(rows, fail_on: nil)
      @rows = rows
      @fail_on = fail_on
      @calls = []
    end

    def get(url, params = {})
      @calls << [ :get, url, params ]
      raise Bottles::Reference::Socrata::Error, "data.example answered 503" if @fail_on == :get

      [ { "latest" => @rows.filter_map { |r| r["asofdate"] }.max } ]
    end

    def all(url, params, order:, page_size: nil)
      @calls << [ :all, url, params.merge("$order" => order) ]
      raise Bottles::Reference::Socrata::Error, "data.example answered 503" if @fail_on == :all

      @rows
    end
  end

  def rows(file) = JSON.parse(file_fixture("reference_bottles/#{file}.json").read)

  def import_oregon(list = rows("oregon")) = Bottles::Reference::Oregon.call(client: FakeClient.new(list))
  def import_connecticut(list = rows("connecticut")) = Bottles::Reference::Connecticut.call(client: FakeClient.new(list))

  # ---- Oregon ---------------------------------------------------------------

  test "Oregon: one row per item code, with a clean name and the list's facts" do
    result = import_oregon

    macallan = ReferenceBottle.find_by!(source: "or", raw_name: "MACALLAN SHERRY OAK 12 YEAR")
    assert_equal "Macallan Sherry Oak 12 Year", macallan.name
    assert_equal 12, macallan.age
    assert_equal 86, macallan.proof
    assert_equal 750, macallan.size_ml
    assert_equal "SCOTCH", macallan.category
    assert_equal "Scotch", macallan.style
    assert_equal Bottles::NameKey.key("Macallan Sherry Oak 12"), macallan.name_key

    rebel = ReferenceBottle.find_by!(source: "or", raw_name: "REBEL 100 PROOF KSBW")
    assert_equal "Rebel 100 Proof Kentucky Straight Bourbon Whiskey", rebel.name
    assert_equal "Bourbon", rebel.style

    sizes = ReferenceBottle.where(source: "or", raw_name: "PENDLETON").pluck(:size_ml)
    assert_operator sizes.size, :>, 1, "each size has its own item code"
    assert_equal ReferenceBottle.where(source: "or").count, ReferenceBottle.where(source: "or").distinct.count(:source_ref)
    assert_equal result.created, ReferenceBottle.where(source: "or").count
  end

  test "Oregon: an age the name does not state is kept only when believable" do
    list = rows("oregon")
    pendleton = list.find { |r| r["description"].strip == "PENDLETON" }
    forester = list.find { |r| r["description"].strip == "OLD FORESTER" }
    pendleton["age"] = "38 YRS"
    forester["age"] = "4 YRS"
    import_oregon(list)

    assert_nil ReferenceBottle.find_by!(source: "or", source_ref: pendleton["itemcode"].strip).age
    assert_equal 4, ReferenceBottle.find_by!(source: "or", source_ref: forester["itemcode"].strip).age
  end

  test "Oregon: flavored whiskey, liqueurs and gift sets are left out and counted" do
    result = import_oregon

    names = ReferenceBottle.where(source: "or").pluck(:raw_name)
    [ "JACK DANIEL'S TENN. FIRE", "KNOB CREEK RYE W/GLASSES", "CALUMET FARM 10YR VAP", "CROWN ROYAL REGAL APPLE",
      "MIDNIGHT MOON APPLE PIE", "SOUTHERN COMFORT 100", "FOUR ROSES S/B 2026 GIFT", "GLENMORANGIE TASTER 100ML 3 PACK" ].each do |name|
      assert_not_includes names, name
    end
    assert_operator result.skipped["a gift set or multi-pack"], :>=, 4
    assert_operator result.skipped["flavored, mixed or another drink"], :>=, 4
    assert_equal result.read, result.created + result.skipped.values.sum
  end

  test "Oregon: asks only for the whiskey categories of the latest snapshot" do
    client = FakeClient.new(rows("oregon"))
    Bottles::Reference::Oregon.call(client: client)

    query = client.calls.find { |kind, *| kind == :all }.last
    assert_includes query["$where"], "asofdate = '#{rows('oregon').map { |r| r['asofdate'] }.max}'"
    assert_includes query["$where"], "'DOMESTIC WHISKEY'"
    assert_includes query["$where"], "'OTHER IMPORTED WHISKY'"
    assert_not_includes query["$where"], "CORDIALS"
    assert_equal "itemcode", query["$order"]
  end

  # ---- Connecticut ----------------------------------------------------------

  test "Connecticut: names that say whiskey or a kind of whiskey come in, cleaned" do
    import_connecticut

    cock = ReferenceBottle.find_by!(source: "ct", raw_name: "CHICKEN COCK SMALL BATCH KENTUCKY STRAIGHT BOURBON WHISKEY")
    assert_equal "Chicken Cock Small Batch Kentucky Straight Bourbon Whiskey", cock.name
    assert_equal "Bourbon", cock.style
    assert cock.producer.present?
    assert_match(/\ALBD\./, cock.source_ref)

    bothan = ReferenceBottle.find_by!(raw_name: "BOTHAN LOWLAND SINGLE MALT SCOTCH BOURBON CASK")
    assert_equal "Single Malt Scotch", bothan.style
    assert_not ReferenceBottle.exists?(raw_name: "DALMORE CIGAR MALT RESERVE (THE)"), "no whiskey word, no known brand"
    michters = ReferenceBottle.find_by!(raw_name: "MICHTER’S CELEBRATION SOUR MASH WHISKEY 115.2PF")
    assert_equal "Michter's Celebration Sour Mash Whiskey 115.2 Proof", michters.name
    assert_equal 115.2, michters.proof
    assert_equal 16, ReferenceBottle.find_by!(raw_name: "ABERLOUR 16 YEAR OLD SCOTCH WHISKY").age
    assert ReferenceBottle.exists?(source: "ct", raw_name: "BLACK DIRT RYE")
  end

  test "Connecticut: everything that is not plainly a whiskey stays out" do
    result = import_connecticut

    names = ReferenceBottle.where(source: "ct").pluck(:raw_name)
    [ "HENDERSON PEACH FLAVORED WHISKEY", "GOOSE ISLAND BOURBON COUNTY BRAND 2 YEAR RESERVE STOUT",
      "BEATBOX BEVERAGES BLUEBERRY LEMONADE MALT 11.10%", "JIM BEAM BOURBON AND COLA", "BENTLEY'S BUTTERSCOTCH",
      "ALMA BRUT CENTENARY TRADITION", "-196 PEACH & MANGO", "BUFFALO TRACE DISTILLERY BOURBON CREAM",
      "JOSH CELLARS RESERVE ZINFANDEL BOURBON BARREL AGED", "CROWN ROYAL WHISKY LEMONADE" ].each do |name|
      assert_not_includes names, name
    end
    assert_operator result.skipped["not a whiskey by its name"], :>=, 3
    assert_operator result.skipped["flavored, mixed or another drink"], :>=, 5
  end

  test "Connecticut: a name that never says whiskey comes in only when Oregon knows its brand" do
    import_connecticut
    assert_not ReferenceBottle.exists?(source: "ct", raw_name: "EAGLE RARE 17YR OLD")
    assert_not ReferenceBottle.exists?(source: "ct", raw_name: "BUFFALO TRACE")

    import_oregon
    result = import_connecticut
    eagle = ReferenceBottle.find_by!(source: "ct", raw_name: "EAGLE RARE 17YR OLD")
    assert_equal "Eagle Rare 17 Year Old", eagle.name
    assert_equal 17, eagle.age
    assert ReferenceBottle.exists?(source: "ct", raw_name: "BUFFALO TRACE")
    assert ReferenceBottle.exists?(source: "ct", raw_name: "MAKER'S MARK 46 CASK STRENGTH 110.8")
    assert_not ReferenceBottle.exists?(source: "ct", raw_name: "JIM BEAM RED STAG"), "a known brand's flavored bottle stays out"
    assert_operator result.created, :>=, 3
  end

  # ---- Both -----------------------------------------------------------------

  test "running an import again changes nothing" do
    first = import_oregon
    stamps = ReferenceBottle.order(:id).pluck(:id, :updated_at)

    travel 1.hour do
      second = import_oregon
      assert_equal 0, second.created
      assert_equal 0, second.updated
      assert_equal first.created, second.unchanged
    end
    assert_equal stamps, ReferenceBottle.order(:id).pluck(:id, :updated_at)
  end

  test "a row the source changed is updated in place, and a row that left the source is kept" do
    import_oregon
    list = rows("oregon")
    changed = list.find { |r| r["description"] == "MACALLAN SHERRY OAK 12 YEAR" }
    gone = list.find { |r| r["description"].strip == "HENRY MCKENNA" }
    changed["proof"] = "88.0"

    result = import_oregon(list - [ gone ])
    assert_equal 0, result.created
    assert_equal 1, result.updated
    assert_equal 88, ReferenceBottle.find_by!(source: "or", source_ref: changed["itemcode"].strip).proof
    assert ReferenceBottle.exists?(source: "or", source_ref: gone["itemcode"].strip), "no deletes"
  end

  test "a network failure writes nothing, logs the failure and raises" do
    import_oregon
    before = ReferenceBottle.order(:id).pluck(:id, :updated_at)
    log = capture_log do
      assert_raises(Bottles::Reference::Socrata::Error) do
        Bottles::Reference::Oregon.call(client: FakeClient.new(rows("oregon"), fail_on: :all))
      end
      assert_raises(Bottles::Reference::Socrata::Error) do
        Bottles::Reference::Connecticut.call(client: FakeClient.new(rows("connecticut"), fail_on: :all))
      end
    end
    assert_equal before, ReferenceBottle.order(:id).pluck(:id, :updated_at)
    assert_match(/Reference bottle import \(or\) failed: Bottles::Reference::Socrata::Error: data.example answered 503/, log)
    assert_match(/Reference bottle import \(ct\) failed/, log)
  end

  test "logs the start, the finish and the counts with the reasons rows were left out" do
    log = capture_log { import_oregon }
    assert_match(/Reference bottle import \(or\) started/, log)
    assert_match(/Reference bottle import \(or\) finished: \d+ rows read, \d+ created, 0 updated, 0 unchanged, \d+ left out \(.*gift set or multi-pack/, log)
  end

  test "the rake task exits non-zero when a source cannot be read" do
    Rails.application.load_tasks unless Rake::Task.task_defined?("bottles:reference:import")
    task = Rake::Task["bottles:reference:import"]
    Bottles::Reference::Oregon.stubs(:call).raises(Bottles::Reference::Socrata::Error, "data.oregon.gov answered 503")

    error = assert_raises(SystemExit) { capture_io { task.reenable; task.invoke("or") } }
    assert_not error.success?
    error = assert_raises(SystemExit) { capture_io { task.reenable; task.invoke("nowhere") } }
    assert_not error.success?
  end

  private

  def capture_log
    io = StringIO.new
    logger = ActiveSupport::Logger.new(io)
    previous = Rails.logger
    Rails.logger = logger
    yield
    io.string
  ensure
    Rails.logger = previous
  end
end
