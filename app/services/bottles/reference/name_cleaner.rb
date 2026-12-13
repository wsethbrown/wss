# Turns a trade listing's name ("EAGLE RARE 17YR OLD", "REBEL 100 PROOF KSBW")
# into one a person would write ("Eagle Rare 17 Year Old", "Rebel 100 Proof
# Kentucky Straight Bourbon Whiskey").
#
# It only re-cases words, spells out the abbreviations in ABBREVIATIONS and
# removes text that is about the package rather than the whiskey (sizes, pack
# counts, stock numbers, notes in brackets). It never adds a word of its own.
module Bottles
  module Reference
    module NameCleaner
      # Written in capitals on the label or by the trade.
      KEEP_UPPER = %w[BIB XO VS VSOP PX LLC USA US NY KY TX II III IV VI VII VIII IX XI XII NAS ABV].to_set.freeze
      # Joining words, lower case unless they start the name.
      SMALL = %w[a an and by de du for in of on the to].to_set.freeze
      # Short titles that are words, not initials.
      SHORT_WORDS = %w[ST MT DR MR MRS JR SR LTD].to_set.freeze
      # Abbreviations both lists use, and what they stand for.
      ABBREVIATIONS = {
        "KSBW" => "Kentucky Straight Bourbon Whiskey",
        "SMSW" => "Single Malt Scotch Whisky",
        "BBN" => "Bourbon", "BRBN" => "Bourbon", "BOURB" => "Bourbon",
        "S/B" => "Single Barrel", "S/M" => "Single Malt",
        "WHSK" => "Whiskey", "TENN." => "Tennessee", "TENN" => "Tennessee",
        "BLK" => "Black", "YR" => "Year", "YRS" => "Year", "YO" => "Year", "PF" => "Proof", "PRF" => "Proof",
        "KSRW" => "Kentucky Straight Rye Whiskey", "SGL" => "Single", "MLT" => "Malt",
        "CNDN" => "Canadian", "DBL" => "Double"
      }.freeze
      # "Mac" names that take a second capital. Everything else starting with
      # Mac (Macallan, Mackmyra) is left alone.
      MAC_NAMES = %w[
        MACGREGOR MACNAUGHTON MACNAUGHTONS MACDUFF MACLEOD MACLEODS MACKINLAY MACKINLAYS
        MACPHAIL MACPHAILS MACARTHUR MACARTHURS MACDONALD MACDONALDS MACKENZIE MACTAVISH
      ].to_set.freeze
      # Bracketed notes that say nothing about the whiskey.
      NOTE = /\((?:[^)]*\b(?:ONLY|WAS|PREVIOUSLY|PROGRAM|BOTTLES?)\b[^)]*|BARREL|OREGON|CANADA|NAS|ND|\d+)\)/i
      SIZE = /\b\d+(?:\.\d+)?\s?(?:ML|MLS|CL|L|LTR|LITER|LITRE|OZ)\b/i
      STOCK_NUMBER = /\s+-\s*SAP\s*\d+\s*\z/i
      # "Limited time offer": a sales note, not part of the name.
      SALES_NOTE = /\bLTO\b/

      # A light-weight (plastic) bottle: packaging, like a size.
      LIGHT_WEIGHT = /\bLT\.?\s*WGT\b\.?/
      # Grains a label joins with an x ("Bourbon x Rye"); the trade runs them together.
      GRAIN = "BOURBON|RYE|WHEAT|MALT"
      # A whiskey word with something run onto it through an x.
      FUSED = /\A(?:[a-z]{3,}x(?:bourbon|whiske?y|scotch|rye|wheat(?:ed)?|malt)|(?:bourbon|whiske?y|scotch|rye|wheat|malt)x[a-z]{3,})\z/i
      ROMAN = /\A[IVXLC]+\z/

      module_function

      # True when a cleaned name still holds a trade code the cleaner could not
      # read: a word of three or more letters with no vowel ("Lhsh", "CFS",
      # "WHK"), or a whiskey word with another run onto it ("Ryexwheated").
      # Such a name is kept in the table but never offered to anyone
      # (ReferenceBottle.suggest). Roman numerals, initials with full stops,
      # the marks in KEEP_UPPER and short titles (Ltd) are explained.
      def unexplained?(name)
        name.to_s.split(%r{[\s/\-,:|&]+}).any? do |token|
          next false if token.match?(/\d/) || token.match?(/\A(?:[A-Za-z]\.)+\z/)

          letters = token.gsub(/[^A-Za-z]/, "")
          upper = letters.upcase
          next false if KEEP_UPPER.include?(upper) || SHORT_WORDS.include?(upper) || (letters == upper && upper.match?(ROMAN))

          (letters.length >= 3 && !letters.match?(/[aeiouy]/i)) || letters.match?(FUSED)
        end
      end

      def clean(raw)
        text = raw.to_s.tr("’‘`", "'").squish
        return "" if text.blank?

        text = text.upcase
        leading_the = text.sub!(/\s*\(THE\)\s*\z/, "")
        text = text.gsub(NOTE, " ").gsub(STOCK_NUMBER, " ").gsub(SIZE, " ").gsub(SALES_NOTE, " ")
        text = text.gsub(LIGHT_WEIGHT, " ").gsub(/\bCNDN WHY\b/, "CNDN WHISKY").gsub(/\b(#{GRAIN})X(#{GRAIN})\b/, '\1 X \2')
        # "O' DRISCOLLS" is one name.
        text = text.gsub(/\b([OD])' (?=[A-Z])/, "\\1'")
        # Ages and proofs written against the number: 17YR, 19Y, 8YO, 115.2PF.
        text = text.gsub(/\b(\d{1,2})\s?(?:YRS?|YO|Y)\b/, '\1 YEAR').gsub(/\b(\d{2,3}(?:\.\d+)?)\s?PF\b/, '\1 PROOF')
        text = "THE #{text}" if leading_the
        words = text.gsub(/[()]/, " ").squish.split
        cased = words.each_with_index.map { |word, i| word_case(word, first: i.zero?) }.join(" ")
        cased.gsub(/\b(#{GRAIN}) X (?=(?:#{GRAIN})\b)/i, '\1 x ')
      end

      def word_case(word, first:)
        return ABBREVIATIONS[word] if ABBREVIATIONS.key?(word)
        return word if KEEP_UPPER.include?(word) || word.match?(/\A(?:[A-Z]\.)+\z/) || word.match?(/\AO[BE]S[VKOQF]\z/)
        return word.downcase if word.match?(/\A\d+(?:ST|ND|RD|TH)\z/)
        return word if word.match?(/\d/)
        # Initials run together: JP, JD, WL.
        return word if word.match?(/\A[B-DF-HJ-NP-TV-XZ]{2,3}\z/) && !SHORT_WORDS.include?(word)
        return word.downcase if SMALL.include?(word.downcase) && !first

        word.split(/([-\/])/).map { |part| part.match?(/\A[-\/]\z/) ? part : capitalize(part) }.join
      end

      def capitalize(part)
        # Leading punctuation (an opening quote) stays in front of the capital.
        lead = part[/\A[^A-Z0-9]+/].to_s
        return lead + capitalize(part.delete_prefix(lead)) if lead.present? && lead != part

        bare = part.delete("'.,")
        return "Mac#{part[3..].capitalize}" if MAC_NAMES.include?(bare)
        return "Mc#{part[2..].capitalize}" if part.match?(/\AMC[A-Z]{2,}/)
        return "#{part[0]}'#{part[2..].capitalize}" if part.match?(/\AO'[A-Z]/)
        return "d'#{part[2..].capitalize}" if part.match?(/\AD'[A-Z]/)

        part.capitalize
      end
    end
  end
end
