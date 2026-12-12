# A hidden list of real bottle names from public trade listings. It helps a
# member fill in the add-a-bottle form and helps an admin tidy a name. These
# rows are never bottles: nothing public lists or links to them.
class CreateReferenceBottles < ActiveRecord::Migration[8.1]
  def change
    create_table :reference_bottles do |t|
      t.string :name, null: false
      t.string :raw_name, null: false
      t.string :name_key, null: false, default: ""
      t.string :producer
      t.string :category
      t.string :style
      t.integer :age
      t.decimal :proof, precision: 5, scale: 1
      t.integer :size_ml
      t.string :source, null: false
      t.string :source_ref, null: false
      t.timestamps
    end
    add_index :reference_bottles, [ :source, :source_ref ], unique: true
    add_index :reference_bottles, :name_key, using: :gin, opclass: :gin_trgm_ops,
              name: "index_reference_bottles_on_name_key_trgm"
  end
end
