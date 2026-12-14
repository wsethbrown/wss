# Package keys survive title changes and different ids in development and production.
# The editor owns the page text, pours, order, pricing and access. Only the artwork
# and the type of tasting are tied to the edition.
class TastingGuide
  Edition = Data.define(:name, :art, :heading, :mode)
  FORMATS = {
    "mint-julep" => [ "What you’ll pour", :recipe ],
    "bourbon-basics" => [ "Four bottles and their labels", :bottles ],
    "glenlivet-and-the-name-thieves" => [ "Four Speyside malts", :bottles ],
    "whisky-from-japan" => [ "Three ages, one distillery", :flight ],
    "a-story-someone-else-wrote" => [ "How to set up a blind tasting", :blind ]
  }.freeze

  EDITIONS = DeckCoverArt::COVERS.to_h do |title, art|
    key = File.basename(art.image, ".*")
    heading, mode = FORMATS.fetch(key, [ "What you’ll pour", :bottles ])
    [ key, Edition.new(title, art, heading, mode) ]
  end.freeze

  SAMPLES = JSON.parse(Rails.root.join("config/tasting_guide_samples.json").read).freeze

  def self.sample_key(title)
    SAMPLES.find { |_, sample| sample["title"] == title }&.first
  end

  def self.options
    EDITIONS.map { |key, edition| [ edition.name, key ] }
  end
end
