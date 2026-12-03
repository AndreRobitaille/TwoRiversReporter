namespace :civic_relationships do
  desc "Import reviewed Local ties and their verified historical or committee records"
  task import: :environment do
    rows = YAML.safe_load_file(Rails.root.join("config/council_civic_connections.yml"))
    CivicRelationship.transaction do
      rows.each do |row|
        people = row.fetch("people").map do |name|
          Member.find_by(name: name) || MemberAlias.find_by!(name: name).member
        end
        CivicRelationship.import_reviewed!(*people, kind: row.fetch("kind"), sources: row.fetch("sources"),
          context: row["context"])
      end

      aging = Committee.find_by!(name: "Committee on Aging")
      { "Mark Bittner" => "City Council Representative", "Betty Bittner" => "Citizen Member",
        "Pamela Stephens" => nil }.each do |name, title|
        member = Member.find_by(name: name) || MemberAlias.find_by!(name: name).member
        minutes = Minutes::VotingRecord.latest_for(member, aging.name)
        next unless minutes

        memberships = member.committee_memberships.where(committee: aging)
        next if memberships.where("ended_on >= ?", Date.new(2026, 9, 14)).exists?

        membership = memberships.current.first_or_initialize
        next if membership.source.in?(%w[official_roster organization_roster admin_manual]) && membership.persisted?

        membership.update!(role: "member", position_title: title || membership.position_title, source: "admin_manual",
          source_url: minutes.source_url, verified_at: Time.current)
      end

      # The April 15 roll call and April 16 reorganizational minutes are in this packet.
      jeff = Member.find_by!(name: "Jeff Dahlke")
      jeff.member_positions.find_or_create_by!(kind: "city_council", ended_on: Date.new(2024, 4, 16)) do |position|
        position.title = "City Council Member"
        position.source = "official_website"
        position.source_url = "https://mccmeetings.blob.core.usgovcloudapi.net/tworivrswi-pubu/MEET-Packet-0a3667b40f544f5faa60d89c5fc48508.pdf#page=5"
        position.verified_at = Time.current
      end
    end
    puts "Imported #{rows.size} reviewed Local ties."
  end

  desc "Preview School Board fallback roster changes (APPLY=1 to persist)"
  task refresh: :environment do
    dry_run = ENV["APPLY"] != "1"
    result = CanonicalRosters::CivicRosters.new(dry_run: dry_run).call
    puts(dry_run ? "Roster preview" : "Roster changes applied")
    result.changes.each { |change| puts "#{change.action}: #{change.subject} (#{change.details})" }
    puts "#{result.changes.size} roster changes."
  end
end
