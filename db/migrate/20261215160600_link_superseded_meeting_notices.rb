class LinkSupersededMeetingNotices < ActiveRecord::Migration[8.1]
  def change
    add_reference :meetings, :superseded_by, foreign_key: { to_table: :meetings }
  end
end
