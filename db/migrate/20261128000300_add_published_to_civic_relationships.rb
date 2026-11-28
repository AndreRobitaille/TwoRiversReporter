class AddPublishedToCivicRelationships < ActiveRecord::Migration[8.1]
  def change
    add_column :civic_relationships, :published, :boolean, default: true, null: false
  end
end
