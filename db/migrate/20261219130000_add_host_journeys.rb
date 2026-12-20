class AddHostJourneys < ActiveRecord::Migration[8.1]
  def change
    add_column :presentation_bottles, :flexible, :boolean, default: false, null: false
    create_table :visitor_journeys do |t|
      t.string :token, null: false, index: { unique: true }
      t.references :user, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.references :presentation, foreign_key: { on_delete: :nullify }
      t.string :source, null: false
      t.string :landing, null: false
      t.string :device, null: false
      t.string :plan
      %i[library deck slides script pricing signup checkout paid].each { |step| t.datetime :"#{step}_at" }
      t.timestamps
      t.index :created_at
    end
  end
end
