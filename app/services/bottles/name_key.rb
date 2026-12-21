# Turns a bottle's name into a comparison key, and compares two keys.
#
# A key is the name's identifying words in order, lowercase, joined by single
# spaces: "Eagle Rare 10 Year Old" and "eagle rare 10" both give
# "eagle rare 10". Bottles store theirs in bottles.name_key (name plus
# distillery) and alternate names store theirs in bottle_aliases.normalized.
#
# The rules cover every style of whiskey. Nothing here is specific to bourbon.
#
# What is normalized:
#   - case, accents, apostrophes, punctuation and runs of spaces
#   - "&" and "and" (both dropped)
#   - ages: "10 yr", "10 years old", "10yo", "ten year old" all become "10"
#   - proof and ABV: "101 proof" becomes "101", "50.5%" becomes "101" (twice
#     the ABV, rounded), so a proof matches however it was written
#   - "No. 12" becomes "12"
#   - phrases that mean one thing become one token (PHRASES below)
#
# What is dropped (FILLER): words that describe a category or a company
# rather than a bottle. Region words (REGIONS) are dropped only when they lead
# into style wording ("Islay single malt Scotch whisky", "Kentucky straight
# bourbon"), so "Wild Turkey Kentucky Spirit" and "Islay Mist" keep theirs.
#
# What is never dropped: anything that tells two products apart. Numbers
# (ages, proofs, years, batch ids) and the words in MARKERS decide whether two
# names conflict; see .compare.
module Bottles
  module NameKey
    # Words that never identify a bottle.
    FILLER = %w[
      the and
      company co inc ltd llc brand
      distillery distilleries distilling distillers distiller
      series batch
      whiskey whiskeys whisky whiskies bourbon scotch straight blended
    ].to_set.freeze

    # Several words that mean one thing. Order matters: longer phrases first.
    # "_style" is a placeholder for style wording that is then dropped.
    PHRASES = [
      [ /\bbottled in bond\b|\bbonded\b/, "bib" ],
      [ /\b(?:cask|barrel) strength\b|\bbarrel proof\b/, "caskstrength" ],
      [ /\bfull proof\b/, "fullproof" ],
      [ /\bsingle (?:barrel|cask)\b/, "singlebarrel" ],
      [ /\bsmall batch\b/, "smallbatch" ],
      [ /\bdistillers edition\b/, "distillersedition" ],
      [ /\b(?:single |pure )?pot still\b/, "potstill" ],
      [ /\bsingle grain\b/, "singlegrain" ],
      [ /\b(?:single|blended) malt\b/, "_style" ]
    ].freeze

    # Dropped only when style wording follows within two words.
    REGIONS = %w[
      islay speyside highland highlands lowland lowlands campbeltown island islands
      kentucky tennessee indiana texas
      scottish irish japanese canadian american indian taiwanese welsh english australian
    ].to_set.freeze
    STYLE_WORDS = (%w[_style whiskey whiskeys whisky whiskies bourbon scotch straight blended]).to_set.freeze

    # Words that separate one product from another in the same family. A
    # marker on one side only is a soft conflict; different markers or
    # different numbers on both sides are a hard conflict.
    MARKERS = %w[
      caskstrength fullproof singlebarrel smallbatch bib distillersedition
      rye wheat wheated malt grain corn
      peated unpeated
      port sherry oloroso px rum madeira sauternes cognac wine mizunara
      toasted double triple
      pick private
    ].to_set.freeze

    NUMBER_WORDS = %w[
      zero one two three four five six seven eight nine ten eleven twelve thirteen
      fourteen fifteen sixteen seventeen eighteen nineteen twenty twenty-one
      twenty-two twenty-three twenty-four twenty-five twenty-six twenty-seven
      twenty-eight twenty-nine thirty
    ].each_with_index.to_h { |word, n| [ word.tr("-", " "), n ] }.freeze
    NUMBER_WORD_PATTERN = NUMBER_WORDS.keys.sort_by { |w| -w.length }.join("|").freeze

    AGE_WORDS = "(?:years?|yrs?|y ?o)(?: old)?"

    # Scores (see .compare and Bottle.match). A pair scoring below SIMILAR_MIN
    # is not offered at all; LIKELY_MIN with nothing in conflict and at least
    # half of the candidate's words accounted for is a likely match.
    SIMILAR_MIN = 0.5
    LIKELY_MIN = 0.7
    LIKELY_MIN_REVERSE = 0.5
    PENALTY = { none: 1.0, soft: 0.8, hard: 0.6 }.freeze

    Result = Struct.new(:score, :base, :coverage, :reverse, :conflict, :relation, keyword_init: true)

    module_function

    # The key for a name, with the distillery's words added once when given.
    def key(name, distillery = nil)
      tokens(name).concat(tokens(distillery)).uniq.join(" ")
    end

    def tokens(text)
      text = text.to_s.unicode_normalize(:nfkd).gsub(/\p{Mn}/, "").gsub(/['’‘`]/, "")
      text = I18n.transliterate(text, replacement: " ").downcase.gsub("&", " and ")
      # Proof and ABV need the decimal point, so they go before punctuation.
      text = text.gsub(/(\d{2,3}(?:\.\d+)?)\s*(?:proof|pf)\b/) { " #{Regexp.last_match(1).to_f.round} " }
      text = text.gsub(/(\d{2}(?:\.\d+)?)\s*%(?:\s*(?:abv|alc\b\.?(?:\s*\/?\s*vol\b\.?)?))?/) { " #{(Regexp.last_match(1).to_f * 2).round} " }
      text = text.gsub(/[^a-z0-9]+/, " ").squish
      text = text.gsub(/\b(#{NUMBER_WORD_PATTERN}) #{AGE_WORDS}\b/) { NUMBER_WORDS[Regexp.last_match(1)].to_s }
      text = text.gsub(/\b(\d{1,2}) ?#{AGE_WORDS}\b/, '\1').gsub(/\b(\d{1,2})y\b/, '\1')
      text = text.gsub(/\bno (\d+)\b/, '\1')
      PHRASES.each { |pattern, token| text = text.gsub(pattern, token) }

      words = text.split
      words.each_with_index.reject { |word, i|
        FILLER.include?(word) || word == "_style" ||
          (REGIONS.include?(word) && words[i + 1, 2].to_a.any? { |later| STYLE_WORDS.include?(later) })
      }.map(&:first).uniq
    end

    # How a typed key relates to a candidate's key.
    #
    #   coverage  share of the typed words found in the candidate (numbers
    #             count half as much as words, so "12" alone carries little)
    #   reverse   share of the candidate's words the typed name accounts for
    #   conflict  :hard when each side has a number or marker the other lacks
    #             ("10" against "17", small batch against cask strength),
    #             :soft when only one side does ("12" against "12 cask
    #             strength"), else :none
    #   relation  :same (the same words), :likely, :similar or :different
    #   score     1.0 for :same, else the blend below times the conflict
    #             penalty; a hard conflict can never outrank a clean match
    #
    # similarity is pg_trgm's word_similarity when the caller has it from SQL;
    # without it the same trigram measure is computed here. prefix: true lets
    # a typed word match the start of a candidate word (search as you type).
    def compare(typed_key, candidate_key, similarity: nil, prefix: false)
      typed = typed_key.to_s.split
      candidate = candidate_key.to_s.split
      if typed.empty? || candidate.empty?
        return Result.new(score: 0.0, base: 0.0, coverage: 0.0, reverse: 0.0, conflict: :none, relation: :different)
      end
      if typed.sort == candidate.sort
        return Result.new(score: 1.0, base: 1.0, coverage: 1.0, reverse: 1.0, conflict: :none, relation: :same)
      end

      pairs = typed.each_with_index.filter_map do |word, i|
        hit = find_match(word, candidate, prefix: prefix, last: i == typed.size - 1)
        [ word, hit ] if hit
      end
      matched_typed = pairs.map(&:first)
      matched_candidate = pairs.map(&:last).uniq
      coverage = weight(matched_typed) / weight(typed)
      reverse = weight(matched_candidate) / weight(candidate)
      similarity ||= trigram_similarity(typed_key, candidate_key)
      base = (0.6 * coverage) + (0.25 * reverse) + (0.15 * similarity.to_f.clamp(0.0, 1.0))

      typed_extra = (typed - matched_typed).select { |w| distinguishing?(w) }
      candidate_extra = (candidate - matched_candidate).select { |w| distinguishing?(w) }
      conflict =
        if typed_extra.any? && candidate_extra.any? then :hard
        elsif typed_extra.any? || candidate_extra.any? then :soft
        else :none
        end

      relation =
        if base < SIMILAR_MIN then :different
        elsif conflict == :none && base >= LIKELY_MIN && reverse >= LIKELY_MIN_REVERSE then :likely
        else :similar
        end
      Result.new(score: (base * PENALTY.fetch(conflict)).round(4), base: base.round(4), coverage: coverage,
                 reverse: reverse, conflict: conflict, relation: relation)
    end

    def numeric?(word) = word.match?(/\d/)

    def distinguishing?(word) = numeric?(word) || MARKERS.include?(word)

    def weight(words) = words.sum { |w| numeric?(w) ? 0.5 : 1.0 }

    # The candidate word a typed word stands for: itself, the word it starts
    # (search as you type), or a near spelling. Numbers and ids only ever
    # match exactly: "10" is not "101" and never "17".
    def find_match(word, candidate, prefix:, last:)
      return word if candidate.include?(word)
      return nil if numeric?(word)

      if prefix && (last ? word.length >= 2 : word.length >= 3)
        started = candidate.find { |c| !numeric?(c) && c.start_with?(word) }
        return started if started
      end
      return nil if word.length < 4

      allowed = word.length >= 7 ? 2 : 1
      candidate.find do |c|
        !numeric?(c) && c.length >= 4 && (c.length - word.length).abs <= allowed &&
          DidYouMean::Levenshtein.distance(word, c) <= allowed
      end
    end

    # pg_trgm's similarity(), for callers with no SQL value at hand.
    def trigram_similarity(a, b)
      first = trigrams(a)
      second = trigrams(b)
      return 0.0 if first.empty? || second.empty?

      (first & second).size.to_f / (first | second).size
    end

    def trigrams(text)
      text.to_s.split.flat_map { |word| "  #{word} ".each_char.each_cons(3).map(&:join) }.to_set
    end
  end
end
