# Imported deck pours were labeled "Pour 1 · 100 proof". The owner retired the
# middle dot as a separator (December 2026); DeckPackageImport now writes
# "Pour 1, 100 proof", and this rewrites the labels already stored. Only labels
# of exactly that imported shape are touched; anything an admin typed stays.
class PourLabelsWithoutTheMiddleDot < ActiveRecord::Migration[8.1]
  def up
    changed = execute(<<~SQL).cmd_tuples
      UPDATE presentation_bottles
      SET label = regexp_replace(label, '^(Pour [0-9]+) · ', '\\1, ')
      WHERE label ~ '^Pour [0-9]+ · '
    SQL
    say "Rewrote #{changed} pour labels"
  end

  def down
    execute(<<~SQL)
      UPDATE presentation_bottles
      SET label = regexp_replace(label, '^(Pour [0-9]+), ', '\\1 · ')
      WHERE label ~ '^Pour [0-9]+, '
    SQL
  end
end
