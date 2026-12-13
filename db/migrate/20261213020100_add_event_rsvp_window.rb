class AddEventRsvpWindow < ActiveRecord::Migration[8.1]
  def change
    add_column :events, :yes_cutoff_hours, :integer, default: 24, null: false
  end
end
