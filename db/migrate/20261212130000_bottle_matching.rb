# Bottle matching: a comparison key on every bottle, alternate names, the old
# slugs of merged bottles, and trigram indexes for typo-tolerant search.
#
# pg_trgm ships with stock PostgreSQL (the postgres:15 image used in
# production and CI includes it) and is a "trusted" extension since
# PostgreSQL 13, so the database owner can enable it without superuser.
class BottleMatching < ActiveRecord::Migration[8.1]
  class MigrationBottle < ActiveRecord::Base
    self.table_name = "bottles"
  end

  def up
    enable_extension "pg_trgm"

    add_column :bottles, :name_key, :string, null: false, default: ""
    # Where a bottle came from. nil = added by a member; a later import marks
    # its rows (for example "seed") so they can be told apart.
    add_column :bottles, :source, :string

    create_table :bottle_aliases do |t|
      t.references :bottle, null: false, foreign_key: true
      t.string :name, null: false
      t.string :normalized, null: false
      t.string :source, null: false, default: "admin"
      t.references :created_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.timestamps
      t.index [ :bottle_id, :normalized ], unique: true
    end

    create_table :bottle_slug_redirects do |t|
      t.string :slug, null: false
      t.references :bottle, null: false, foreign_key: true
      t.timestamps
      t.index :slug, unique: true
    end

    MigrationBottle.reset_column_information
    MigrationBottle.find_each do |bottle|
      bottle.update_columns(name_key: Bottles::NameKey.key(bottle.name, bottle.distillery))
    end

    add_index :bottles, :name_key, using: :gin, opclass: :gin_trgm_ops, name: "index_bottles_on_name_key_trgm"
    add_index :bottle_aliases, :normalized, using: :gin, opclass: :gin_trgm_ops, name: "index_bottle_aliases_on_normalized_trgm"
    add_index :bottles, :source
  end

  def down
    drop_table :bottle_slug_redirects
    drop_table :bottle_aliases
    remove_column :bottles, :source
    remove_column :bottles, :name_key
    disable_extension "pg_trgm"
  end
end
