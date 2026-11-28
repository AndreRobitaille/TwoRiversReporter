class CreateCivicRelationships < ActiveRecord::Migration[8.1]
  def change
    create_table :civic_relationships do |t|
      t.references :first_member, null: false, foreign_key: { to_table: :members }, index: false
      t.references :second_member, null: false, foreign_key: { to_table: :members }
      t.string :kind, null: false
      t.jsonb :sources, null: false, default: {}
      t.text :context
      t.timestamps

      t.index [ :first_member_id, :second_member_id ], unique: true
      t.check_constraint "first_member_id < second_member_id", name: "civic_relationship_members_ordered"
      t.check_constraint "kind IN ('spouse', 'former_spouse')", name: "civic_relationship_kind"
    end
  end
end
