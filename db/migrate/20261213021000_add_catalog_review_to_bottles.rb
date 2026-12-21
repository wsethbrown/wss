class AddCatalogReviewToBottles < ActiveRecord::Migration[8.1]
  def change
    add_column :bottles, :catalog_checked_at, :datetime
    add_reference :bottles, :catalog_checked_by, foreign_key: { to_table: :users, on_delete: :nullify }
    add_index :bottles, "lower(btrim(name))", name: "index_bottles_on_folded_name"
  end
end
