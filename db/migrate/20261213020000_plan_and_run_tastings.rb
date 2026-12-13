class PlanAndRunTastings < ActiveRecord::Migration[8.1]
  def change
    create_table :event_drafts do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.references :society, null: false, foreign_key: { on_delete: :cascade }
      t.jsonb :plan, null: false, default: {}
      t.integer :lock_version, null: false, default: 0
      t.timestamps
    end

    add_column :events, :current_pour_id, :bigint
    add_column :events, :tasting_finished_at, :datetime
    add_column :event_bottles, :revealed_at, :datetime
    create_table :tasting_scores do |t|
      t.references :event_bottle, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.decimal :rating, precision: 2, scale: 1, null: false
      t.text :notes
      t.timestamps
      t.index [ :event_bottle_id, :user_id ], unique: true
    end
  end
end
