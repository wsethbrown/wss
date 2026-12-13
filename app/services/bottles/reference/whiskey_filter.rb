# Decides whether a trade listing's name is a whiskey worth offering as a
# suggestion, and reads what the name says about it. Both lists carry
# flavored whiskeys, liqueurs, canned drinks, gift sets and (in Connecticut)
# every other drink sold in the state. The rule leans toward leaving a row
# out: a missing suggestion costs a member some typing, a wrong one puts a
# beer or a liqueur in front of them as a whiskey.
module Bottles
  module Reference
    module WhiskeyFilter
      # The name says whiskey outright.
      WHISKEY = /\bWHISK(?:E?Y|IES|EYS)\b/
      # The name says a kind of whiskey.
      KIND = /\bBOURBON\b|\bSCOTCH\b|\bRYE\b|\b(?:SINGLE|BLENDED|PURE) MALT\b/

      # "Bourbon barrel" and "bourbon cask" describe the wood, not the drink:
      # usually a wine or a beer aged in one, sometimes a Scotch.
      BOURBON_WOOD = /\bBOURBON (?:BARREL|CASK)S?\b/

      # A cask finish names another drink without being one.
      CASK = "(?! (?:\\w+ )?(?:CASKS?|BARRELS?|FINISH(?:ED)?)\\b)"
      OTHER_DRINKS = %w[
        VODKA GIN RUM RHUM TEQUILA MEZCAL BRANDY COGNAC SCHNAPPS BEER ALE ALES STOUT LAGER IPA PORTER
        PILSNER SAISON CIDER MEAD SAKE SOJU SHOCHU CABERNET CHARDONNAY ZINFANDEL MERLOT PINOT
      ].freeze
      # Never a whiskey bottle, whatever else the name says.
      NEVER = [
        /\bLIQUEUR|\bFLAVOU?R|\bFLAV\b|\bCREAM\b|\bCREME\b|\bCOCKTAIL|\bCOLA\b|\bCOKE\b|\bRTD\b|\bSELTZER/,
        /MALT BEVERAGE|\bMALT LIQUOR|\bHIGHBALL|\bLEMONADE|\bTEA\b|\bPUNCH\b|\bNOG\b|\bMOONSHINE|\bSHINE\b|\bMOON\b/,
        /\bBITTERS\b|\bSYRUP\b|\bMIXER\b|\bMANHATTAN\b|\bOLD FASHIONED\b|\bSOUR\b(?! MASH)|\bMULE\b|\bSMASH\b|\bSPRITZ/,
        /\bHONEY\b|\bCINNAMON\b|\bAPPLE\b|\bPEACH\b|\bPEANUT\b|\bPB ?& ?J\b|\bVANILLA\b|\bCARAMEL\b|\bCOFFEE\b/,
        /\bESPRESSO\b|\bCOLD BREW\b|\bCHOCOLATE\b|\bPECAN\b|\bBLACKBERRY\b|\bWATERMELON\b|\bPICKLE|\bSALTED\b|\bMANGO\b/,
        /\bPINEAPPLE\b|\bSTRAWBERRY\b|\bBANANA\b|\bCOCONUT\b|\bORANGE\b|\bLEMON\b|\bLIME\b|\bROOT BEER\b|\bSPICED\b/,
        /\bCHERRY\b(?! (?:WOOD|CASK|BARREL|FINISH))|\bCHERRIES\b|\bMAPLE\b(?! (?:CASK|BARREL|FINISH|WOOD))/,
        /\bFIREBALL\b|\bSINFIRE\b|\bFIRE\b|SOUTHERN COMFORT|\bRED STAG\b|\bHOWLER HEAD\b|\bSHANKY/,
        /\bRED BLEND\b|\bRED WINE\b#{CASK}|\bWINERY\b|\bVINEYARDS?\b|\bCELLARS\b|\bBREWING\b|\bBREWERY\b/,
        /\bBARREL[- ]AGED\b|\bBOURBON COUNTY\b/,
        /\b(?:#{OTHER_DRINKS.join('|')})\b#{CASK}/
      ].freeze
      # A gift set or a multi-pack, not a bottle of its own.
      PACK = /\bGIFT\b|\bW\/|\bWITH\b|\bPACKS?\b|\bPK\b|\bVAP\b|\bCOMBO\b|\bSAMPLER\b|\bVARIETY\b|\bCANS?\b|\bKEGGED\b|\bMINIS?\b|\d\s?X\s?\d/
      # Words too general to be the start of a brand name.
      GENERIC = %w[
        STRAIGHT BOURBON WHISKEY WHISKY RYE SINGLE MALT SMALL BATCH BARREL RESERVE BLENDED KENTUCKY TENNESSEE
        AMERICAN IRISH CANADIAN SCOTCH JAPANESE THE AND OF CASK PRIVATE SELECT PROOF DOUBLE BLACK OREGON
      ].to_set.freeze

      module_function

      def normalize(name) = name.to_s.tr("’‘`", "'").upcase.squish

      # :whiskey (says whiskey), :kind (says bourbon, rye, Scotch or a malt) or nil.
      def keyword(name)
        name = normalize(name)
        if name.match?(WHISKEY) then :whiskey
        elsif name.gsub(BOURBON_WOOD, " ").match?(KIND) then :kind
        end
      end

      # Why a name is left out, or nil when nothing rules it out.
      def excluded(name)
        name = normalize(name)
        return "a gift set or multi-pack" if name.match?(PACK)
        return "flavored, mixed or another drink" if NEVER.any? { |pattern| name.match?(pattern) }
        # A strength under 20% is a beer, a wine or a canned drink.
        return "flavored, mixed or another drink" if name.scan(/(\d+(?:\.\d+)?)\s?%/).any? { |(n)| n.to_f < 20 }

        nil
      end

      # The first two words of a name when they could be a brand ("EAGLE
      # RARE", "MAKER'S MARK"): both plain words, neither a general one.
      def brand_prefix(name)
        words = normalize(name).split.first(2)
        return unless words.size == 2 && words.all? { |w| w.match?(/\A[A-Z][A-Z'.]+\z/) }
        return if words.any? { |w| GENERIC.include?(w) }

        words.join(" ")
      end

      # ---- What a name says about the bottle ---------------------------------

      def age(name)
        normalize(name)[/\b(\d{1,2})\s?(?:YEARS?|YRS?|YO|Y)\b/, 1]&.to_i
      end

      # Proof written as proof, as a strength, or as a bare decimal in the
      # cask-strength range ("MAKER'S MARK CASK STRENGTH 110.8").
      def proof(name)
        name = normalize(name)
        value = name[/\b(\d{2,3}(?:\.\d+)?)\s?(?:PROOF|PF)\b/, 1]&.to_f
        value ||= (name[/\b(\d{2}(?:\.\d+)?)\s?%/, 1] || name[/\bABV (\d{2}(?:\.\d+)?)\b/, 1] || name[/\b(\d{2}(?:\.\d+)?) ABV\b/, 1])&.to_f&.*(2)
        value ||= name[/\b(1[0-4]\d\.\d)\b/, 1]&.to_f
        value if value && value.between?(40, 160)
      end

      # A short style for the form, from the name and what the source says
      # about category and country. nil when nothing says: Oregon's "domestic
      # whiskey" covers bourbon, rye and the rest, so it is not a style.
      def style(name, category: nil, country: nil)
        name = normalize(name)
        category = category.to_s.upcase
        scotch = category == "SCOTCH" || name.match?(/\bSCOTCH\b|\bSMSW\b/)
        name = name.gsub(BOURBON_WOOD, " ")
        if name.match?(/\bBOURBON\b|\bBBN\b|\bBRBN\b|\bBOURB\b|\bKSBW\b/) then "Bourbon"
        elsif name.match?(/\bRYE\b/) && !name.match?(/\bHIGH RYE\b/) then "Rye"
        elsif name.match?(/\bSINGLE MALT\b|\bS\/M\b|\bSMSW\b/) then scotch ? "Single Malt Scotch" : "Single Malt"
        elsif scotch then name.match?(/\bBLENDED\b/) ? "Blended Scotch" : "Scotch"
        elsif category == "IRISH" || name.match?(/\bIRISH\b/) then "Irish"
        elsif category == "CANADIAN" || name.match?(/\bCANADIAN\b/) then "Canadian"
        elsif country.to_s.casecmp?("Japan") || name.match?(/\bJAPANESE\b/) then "Japanese"
        elsif name.match?(/\bTENN(?:ESSEE|\.)?\b/) then "Tennessee Whiskey"
        end
      end
    end
  end
end
