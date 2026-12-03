class AttributeJointBoardBusiness < ActiveRecord::Migration[8.1]
  def change
    add_reference :agenda_items, :acting_committee, foreign_key: { to_table: :committees, on_delete: :nullify }
    add_reference :motions, :acting_committee, foreign_key: { to_table: :committees, on_delete: :nullify }
    add_reference :motions, :moved_by, foreign_key: { to_table: :members, on_delete: :nullify }
    add_column :meeting_attendances, :board_statuses, :jsonb, null: false, default: {}
  end
end
