module Bottles
  # Never infer an image from the fuzzy search score or a member alias.
  # In particular, preserve edition, cask, age and strength distinctions.
  module Photographs
    INDEX = YAML.safe_load_file(Rails.root.join("config/catalog/photographs.yml")).each_with_object({}) do |(key, entry), index|
      next unless entry.fetch("license") == "CC0-1.0"

      entry.fetch("names").each do |name|
        index[name.downcase] = [ "catalog/#{key}.webp", entry.fetch("abv"), entry.fetch("require_strength", false) ]
      end
    end.freeze

    def self.asset(record, large: false)
      path, strength, required = INDEX[record.name.to_s.squish.downcase.tr("’", "'")]
      return unless path && (record.abv == strength || (!required && record.abv.nil?))

      large ? path : path.sub(".webp", "-thumb.webp")
    end
  end
end
