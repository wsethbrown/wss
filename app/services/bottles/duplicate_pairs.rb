# Likely duplicate pairs across the whole catalog, for the admin cleanup page.
#
# SQL proposes pairs whose keys are trigram-similar (pg_trgm's % operator,
# through the index); Bottles::NameKey then keeps only the pairs it calls the
# same bottle or a likely match with nothing in conflict, so "Eagle Rare 10"
# and "Eagle Rare 17" are never listed. Two queries whatever the catalog size.
class Bottles::DuplicatePairs
  Pair = Struct.new(:first, :second, :score, :relation, keyword_init: true)

  # Pairs handed to the scorer, and pairs shown.
  POOL = 1_000
  LIMIT = 100

  def self.call(limit: LIMIT)
    rows = Bottle.connection.select_rows(<<~SQL.squish, "Bottle duplicate pairs")
      SELECT a.id, b.id, a.name, b.name, a.name_key, b.name_key
      FROM bottles a
      JOIN bottles b ON a.id < b.id AND a.name_key % b.name_key
      WHERE a.abv IS NULL OR b.abv IS NULL OR a.abv = b.abv
      ORDER BY similarity(a.name_key, b.name_key) DESC, a.id, b.id
      LIMIT #{POOL}
    SQL

    scored = rows.filter_map do |first_id, second_id, first_name, second_name, first_key, second_key|
      best = [ [ first_key, second_key ], [ second_key, first_key ],
               [ Bottles::NameKey.key(first_name), Bottles::NameKey.key(second_name) ],
               [ Bottles::NameKey.key(second_name), Bottles::NameKey.key(first_name) ] ]
             .map { |typed, candidate| Bottles::NameKey.compare(typed, candidate) }
             .select { |result| result.relation.in?(%i[same likely]) }
             .max_by(&:score)
      [ first_id, second_id, best ] if best
    end
    top = scored.sort_by { |first_id, second_id, result| [ -result.score, first_id, second_id ] }.first(limit)

    bottles = Bottle.where(id: top.flat_map { |first_id, second_id, _| [ first_id, second_id ] }).index_by(&:id)
    top.filter_map do |first_id, second_id, result|
      next unless bottles[first_id] && bottles[second_id]

      Pair.new(first: bottles[first_id], second: bottles[second_id], score: result.score, relation: result.relation)
    end
  end
end
