class AddTastingGuideToPresentations < ActiveRecord::Migration[8.1]
  def change
    add_column :presentations, :tasting_guide, :string
  end
end
