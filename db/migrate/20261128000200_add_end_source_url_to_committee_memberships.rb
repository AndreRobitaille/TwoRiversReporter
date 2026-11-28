class AddEndSourceUrlToCommitteeMemberships < ActiveRecord::Migration[8.1]
  def change
    add_column :committee_memberships, :end_source_url, :string
  end
end
