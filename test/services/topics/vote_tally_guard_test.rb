require "test_helper"

class Topics::VoteTallyGuardTest < ActiveSupport::TestCase
  test "drops an impossible council tally and keeps the sentence" do
    guard = guard_for("City Council")

    assert_equal "Council voted on Nov. 2", guard.sanitize("Council voted 10-0 on Nov. 2")
    assert_equal "Council voted to terminate the lease.", guard.sanitize("Council voted 10-0 to terminate the lease.")
    assert_equal "Council voted on Nov. 2", guard.sanitize("Council voted 10 to 0 on Nov. 2")
    assert_equal "Council voted on Nov. 2", guard.sanitize("Council voted 10\u20130 on Nov. 2")
    assert_equal [ "10-0", "10-0", "10 to 0", "10\u20130" ], guard.removals.map(&:tally)
  end

  test "keeps a tally the seated body can cast" do
    guard = guard_for("City Council")

    assert_equal "Council voted 9-0 on Nov. 2", guard.sanitize("Council voted 9-0 on Nov. 2")
    assert_equal "Council voted 5-4 to approve the grant.", guard.sanitize("Council voted 5-4 to approve the grant.")
    assert_empty guard.removals
  end

  test "leaves dates, page ranges, ratios, and numbers outside a vote" do
    guard = guard_for("City Council")
    texts = [
      "The hearing is Nov. 2.",
      "Council voted on Nov. 2.",
      "Council voted Nov. 10-12.",
      "The vote is described on pages 10-12.",
      "The parcel split follows a 2-1 ratio.",
      "Staff cited a 12-3 ratio of grants to loans.",
      "The drawing uses a 12-3 grid."
    ]

    texts.each { |text| assert_equal text, guard.sanitize(text) }
    assert_equal "Council voted.", guard.sanitize("Council voted 12-3.")
  end

  test "uses an official roster cap and ignores an attendance-derived roster" do
    commission = Committee.create!(name: "Plan Commission")
    seat(commission, 6, source: "official_roster")
    seat(commission, 1, source: "admin_manual")
    seat(commission, 4, source: "ai_extracted")
    guard = guard_for("Plan Commission", committee: commission)

    assert_equal "Plan Commission voted 4-3.", guard.sanitize("Plan Commission voted 4-3.")
    assert_equal "Plan Commission voted.", guard.sanitize("Plan Commission voted 5-3.")

    harbor = Committee.create!(name: "Harbor Commission")
    seat(harbor, 7, source: "ai_extracted")
    extracted = guard_for("Harbor Commission", committee: harbor)

    assert_equal "Harbor Commission voted 10-0.", extracted.sanitize("Harbor Commission voted 10-0.")
  end

  test "keeps the city council cap when the roster is larger than nine" do
    council = Committee.create!(name: "City Council")
    seat(council, 12, source: "official_roster")
    guard = guard_for("City Council", committee: council)

    assert_equal "Council voted.", guard.sanitize("Council voted 10-0.")
    assert_equal "Council voted 9-0.", guard.sanitize("Council voted 9-0.")
  end

  test "matches a committee alias and the council short name" do
    council = Committee.create!(name: "City Council")
    council.committee_aliases.create!(name: "Common Council")
    guard = guard_for("City Council", committee: council)

    assert_equal "Common Council voted.", guard.sanitize("Common Council voted 10-0.")
    assert_equal "The council voted.", guard.sanitize("The council voted 6-4.")
  end

  test "keeps an unnamed tally when another body has no cap" do
    topic = Topic.create!(name: "Pier lease", status: "approved")
    council = Meeting.create!(body_name: "City Council", starts_at: 1.day.ago, detail_page_url: "http://example.com/council-cap")
    harbor = Committee.create!(name: "Harbor Commission")
    harbor_meeting = Meeting.create!(
      body_name: "Harbor Commission", committee: harbor, starts_at: 2.days.ago,
      detail_page_url: "http://example.com/harbor-cap"
    )
    harbor_meeting.agenda_items.create!(title: "Lease", order_index: 1).topics << topic
    guard = Topics::VoteTallyGuard.for(topic: topic, meeting: council)

    assert_equal "Residents heard they voted 10-0 yesterday.", guard.sanitize("Residents heard they voted 10-0 yesterday.")
    assert_equal "Council voted yesterday.", guard.sanitize("Council voted 10-0 yesterday.")
  end

  test "logs each stripped tally" do
    guard = guard_for("City Council")
    guard.sanitize("Council voted 10-0 on Nov. 2")
    logger = Logger.new(io = StringIO.new)

    guard.log!(topic_id: 42, logger: logger)

    assert_match(/stripped "10-0" \(10 exceeds 9 seated\) topic_id=42/, io.string)
  end

  test "keeps a council tally when the next sentence names a smaller body" do
    topic = Topic.create!(name: "Lease review", status: "approved")
    council = Meeting.create!(
      body_name: "City Council", starts_at: 1.day.ago,
      detail_page_url: "http://example.com/council-sentence"
    )
    commission = Committee.create!(name: "Plan Commission")
    seat(commission, 7, source: "official_roster")
    plan = Meeting.create!(
      body_name: "Plan Commission", committee: commission, starts_at: 2.days.ago,
      detail_page_url: "http://example.com/plan-sentence"
    )
    plan.agenda_items.create!(title: "Site plan", order_index: 1).topics << topic
    guard = Topics::VoteTallyGuard.for(topic: topic, meeting: council)
    text = "Council approved the lease 5-4. Plan Commission will review the site plan."

    assert_equal text, guard.sanitize(text)
  end

  test "keeps a tally when one sentence names two bodies" do
    topic = Topic.create!(name: "Lease referral", status: "approved")
    council = Meeting.create!(
      body_name: "City Council", starts_at: 1.day.ago,
      detail_page_url: "http://example.com/council-clause"
    )
    commission = Committee.create!(name: "Plan Commission")
    seat(commission, 7, source: "official_roster")
    plan = Meeting.create!(
      body_name: "Plan Commission", committee: commission, starts_at: 2.days.ago,
      detail_page_url: "http://example.com/plan-clause"
    )
    plan.agenda_items.create!(title: "Referral", order_index: 1).topics << topic
    guard = Topics::VoteTallyGuard.for(topic: topic, meeting: council)
    text = "Council voted 10-0 after the Plan Commission recommendation."

    assert_equal text, guard.sanitize(text)
  end

  test "keeps a measured range next to approval wording" do
    guard = guard_for("City Council")

    assert_equal "Council approved a 10-12 foot setback.", guard.sanitize("Council approved a 10-12 foot setback.")
    assert_equal "Council approved a 10-12% increase.", guard.sanitize("Council approved a 10-12% increase.")
  end

  test "school board cap is seven" do
    guard = guard_for("Two Rivers School Board")

    assert_equal "The school board voted.", guard.sanitize("The school board voted 8-0.")
    assert_equal "The school board voted 4-3.", guard.sanitize("The school board voted 4-3.")
  end

  private

  def guard_for(body_name, committee: nil)
    topic = Topic.create!(name: "Lease #{SecureRandom.hex(4)}", status: "approved")
    meeting = Meeting.create!(
      body_name: body_name, committee: committee, starts_at: 1.day.ago,
      detail_page_url: "http://example.com/#{SecureRandom.hex(4)}"
    )
    Topics::VoteTallyGuard.for(topic: topic, meeting: meeting)
  end

  def seat(committee, count, source:)
    count.times do |index|
      member = Member.create!(name: "#{committee.name} #{source} #{index} #{SecureRandom.hex(3)}")
      committee.committee_memberships.create!(member: member, role: "member", source: source)
    end
  end
end
