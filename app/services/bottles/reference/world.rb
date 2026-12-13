module Bottles
  module Reference
    class World < Importer
      def source = "world"

      private

      def fetch
        YAML.safe_load_file(Rails.root.join("config/catalog/world.yml")).flat_map do |group|
          group.fetch("bottles").map do |key, value|
            name, abv = Array(value)
            { source_ref: key, raw_name: name, name: name, style: group.fetch("style"),
              category: group.fetch("country"), age: WhiskeyFilter.age(name), proof: abv && abv * 2 }
          end
        end
      end

      def build(row) = row
    end
  end
end
