# The library can use a different photograph from the first projected slide.
# Match the editorial title exactly across databases. Unlisted titles retain
# the uploaded cover, including after a rename until the entry is updated.
class DeckCoverArt
  Entry = Data.define(:image, :alt, :position, :author, :source, :license, :license_url)

  COVERS = JSON.parse(Rails.root.join("config/deck_covers.json").read)
               .transform_values { |row| Entry.new(**row.symbolize_keys) }.freeze

  def self.for(deck)
    COVERS[deck.title]
  end
end
