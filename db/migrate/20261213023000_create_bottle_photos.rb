class CreateBottlePhotos < ActiveRecord::Migration[8.1]
  def change
    create_table :bottle_photos do |t|
      t.references :bottle, null: false, foreign_key: true
      t.references :user, foreign_key: { on_delete: :nullify }
      t.references :reviewer, foreign_key: { to_table: :users, on_delete: :nullify }
      t.string :status, null: false, default: "pending"
      t.string :submitted_name, null: false
      t.datetime :consented_at, null: false
      t.datetime :reviewed_at
      t.timestamps
    end
    add_index :bottle_photos, [ :bottle_id, :user_id ], unique: true, where: "status = 'pending'"
  end
end
