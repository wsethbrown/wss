# Oregon's monthly price list (OLCC, data.oregon.gov, dataset vmf2-f83h):
# item code, description, category, size, age and proof for every spirit the
# state sells. Only the whiskey categories of the latest month are read, one
# row per item code (a bottle sold in three sizes has three item codes; they
# are folded together when suggesting, not here).
module Bottles
  module Reference
    class Oregon < Importer
      URL = "https://data.oregon.gov/resource/vmf2-f83h.json".freeze
      CATEGORIES = [ "DOMESTIC WHISKEY", "WHISKEY", "SCOTCH", "IRISH", "CANADIAN", "OTHER IMPORTED WHISKY" ].freeze
      COLUMNS = "itemcode,description,category,size,age,proof,containertype,countryoforigin".freeze

      def source = "or"

      private

      def fetch
        latest = client.get(URL, "$select" => "max(asofdate) AS latest").first&.fetch("latest", nil)
        raise Socrata::Error, "the Oregon list has no monthly snapshot" if latest.blank?
        raise Socrata::Error, "unexpected snapshot date #{latest.inspect}" unless latest.match?(/\A[\dT:.\-]+\z/)

        Rails.logger.info "Reference bottle import (or): reading the #{latest.to_s.first(10)} snapshot"
        categories = CATEGORIES.map { |c| "'#{c}'" }.join(",")
        client.all(URL, { "$select" => COLUMNS, "$where" => "asofdate = '#{latest}' AND category in (#{categories})" },
                   order: "itemcode")
      end

      def build(row)
        raw = row["description"].to_s.squish
        return "with no name or item code" if raw.blank? || row["itemcode"].blank?
        return "a gift set or multi-pack" unless row["containertype"].to_s == "Bottle"

        reason = WhiskeyFilter.excluded(raw)
        return reason if reason

        { source_ref: row["itemcode"].to_s.strip, raw_name: raw, name: NameCleaner.clean(raw),
          category: row["category"],
          style: WhiskeyFilter.style(raw, category: row["category"], country: row["countryoforigin"]),
          age: WhiskeyFilter.age(raw) || listed_age(row["age"]),
          proof: row["proof"].presence&.to_f&.then { |p| p if p.between?(40, 160) } || WhiskeyFilter.proof(raw),
          size_ml: size_ml(row["size"]) }
      end

      # The list's own age column, when believable. A few rows carry numbers
      # no whiskey has ("38 YRS" on a blended Canadian); the name wins, and an
      # age over MAX_LISTED_AGE that the name does not state is dropped.
      MAX_LISTED_AGE = 30

      def listed_age(value)
        years = value.to_s[/\d+/]&.to_i
        years if years&.between?(1, MAX_LISTED_AGE)
      end

      def size_ml(size)
        case size.to_s.upcase.squish
        when /\A(\d+(?:\.\d+)?) ?ML\z/ then Regexp.last_match(1).to_f.round
        when /\A(\d+(?:\.\d+)?) ?L\z/ then (Regexp.last_match(1).to_f * 1000).round
        when "LITER" then 1000
        end
      end
    end
  end
end
