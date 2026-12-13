# Connecticut's liquor brand registrations (data.ct.gov, dataset u6ds-fzyp,
# public domain): the name of every drink registered for sale in the state
# and the company that registered it. Names only, and every kind of drink,
# so most rows are left out.
#
# A row is kept when nothing rules it out (WhiskeyFilter.excluded) and one of
# these is true:
#   1. the name says whiskey or whisky;
#   2. the name says bourbon, rye, Scotch or single/blended/pure malt (but
#      not "bourbon barrel" or "bourbon cask", which is usually a wine or a
#      beer aged in one);
#   3. the name starts with the first two words of a whiskey in the Oregon
#      list ("EAGLE RARE 17YR OLD", "MAKER'S MARK 46"), which is how the
#      many whiskeys whose names never say whiskey get in. Run Oregon first.
module Bottles
  module Reference
    class Connecticut < Importer
      URL = "https://data.ct.gov/resource/u6ds-fzyp.json".freeze
      COLUMNS = "brand_name,ct_registration_number,out_of_state_shipper".freeze
      PAGE_SIZE = 20_000

      def source = "ct"

      private

      def fetch
        client.all(URL, { "$select" => COLUMNS }, order: "ct_registration_number", page_size: PAGE_SIZE)
      end

      def build(row)
        raw = row["brand_name"].to_s.squish
        return "with no name or registration number" if raw.blank? || row["ct_registration_number"].blank?

        known = WhiskeyFilter.keyword(raw) || (:brand if whiskey_brands.include?(WhiskeyFilter.brand_prefix(raw)))
        return "not a whiskey by its name" unless known

        reason = WhiskeyFilter.excluded(raw)
        return reason if reason

        { source_ref: row["ct_registration_number"].to_s.strip, raw_name: raw, name: NameCleaner.clean(raw),
          producer: NameCleaner.clean(row["out_of_state_shipper"]).presence,
          style: WhiskeyFilter.style(raw), age: WhiskeyFilter.age(raw), proof: WhiskeyFilter.proof(raw) }
      end

      # Two-word brand names that start a whiskey in the Oregon list.
      def whiskey_brands
        @whiskey_brands ||= ReferenceBottle.where(source: "or").pluck(:raw_name)
                                           .filter_map { |name| WhiskeyFilter.brand_prefix(name) }.to_set.tap do |brands|
          Rails.logger.info "Reference bottle import (ct): #{brands.size} whiskey brand names known from the Oregon list" \
                            "#{' (none: import Oregon first to match names that never say whiskey)' if brands.empty?}"
        end
      end
    end
  end
end
