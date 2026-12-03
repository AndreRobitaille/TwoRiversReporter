require "test_helper"

class JointDevelopmentBoardsTest < ActionDispatch::IntegrationTest
  setup do
    @bidc, @cda = DevelopmentBoards::NAMES.values.map { |name| Committee.create!(name: name) }
    @member = Member.create!(name: "Tracey Koach")
    @other = Member.create!(name: "Thomas Christensen")
    @meeting = @bidc.meetings.create!(body_name: "Joint BIDC and CDA", starts_at: 1.week.ago, detail_page_url: "https://example.test/joint")
    @proposal = @meeting.motions.create!(description: "Provide financing for the popcorn expansion", outcome: "passed")
    @counter = @meeting.motions.create!(description: "Counter the Sandy Bay lot offer", outcome: "passed")
    @unknown = @meeting.motions.create!(description: "Set an independent valuation date", outcome: "passed")
    @counter.votes.create!(member: @member, value: "abstain")
    @unknown.votes.create!(member: @member, value: "yes")
    @meeting.meeting_attendances.create!(member: @member, status: "present", attendee_type: "voting_member")
    @meeting.meeting_attendances.create!(member: @other, status: "absent", attendee_type: "voting_member")
    @counter.votes.create!(member: @other, value: "absent", evidence_basis: "attendance_derived")
    @minutes = @meeting.meeting_documents.create!(document_type: "minutes_pdf", source_url: "https://example.test/joint.pdf", extracted_text: <<~TEXT)
      Roll Call. BIDC Members present: Tracey Koach. Absent: Thomas Christensen.
      CDA Members present: Tracey Koach. Public input. None.
      4. BIDC business. Koach moved to provide financing for the popcorn expansion. Passed by voice vote.
      5. CDA business. Motion to counter the Sandy Bay lot offer. Passed, with Koach abstaining.
      6. Reconvene in open session. Motion to set an independent valuation date.
    TEXT
  end

  test "joint minutes lead to separate rosters and decisions and a single combined ballot" do
    meeting_ids = [ @meeting.id ]
    ballot_ids = @member.votes.order(:id).ids
    2.times { DevelopmentBoards::Reconcile.call(@meeting) }
    assert_equal @bidc, @proposal.reload.acting_committee
    assert_equal @member, @proposal.moved_by
    assert_empty @proposal.votes
    assert_equal @cda, @counter.reload.acting_committee
    assert_not @counter.votes.exists?(member: @other)
    assert_nil @unknown.reload.acting_committee
    assert_equal ballot_ids, ResidentContent::OfficialProfile.new(@member).votes.reorder(:id).ids
    [ @bidc, @cda ].each { |board| assert_equal meeting_ids, DevelopmentBoards.meetings_for(board).ids }
    get committee_path(@cda.slug)
    assert_response :success
    assert_select "#recent-work", text: /Counter the Sandy Bay/
    assert_select "#recent-work", text: /popcorn|independent valuation/, count: 0
    assert_select "#recent-work a[href=?]", @minutes.source_url, text: "Meeting minutes"
    assert_select "#recent-work a[href=?]", meeting_path(@meeting)
    assert_select ".committee-roster", text: /Christensen/, count: 0
    get css_select(".committee-roster a[href*='#{member_path(@member)}?']").sole["href"]
    assert_response :success
    assert_select ".record-work", text: /Abstain/
    assert_select ".record-work", text: /popcorn|independent valuation/, count: 0
    get committee_path(@bidc.slug)
    assert_select "#recent-work", text: /popcorn/
    assert_select "#recent-work", text: /Sandy Bay|independent valuation/, count: 0
    assert_select ".committee-roster", text: /Christensen/
    get member_path(@member, committee: @bidc.slug)
    assert_select ".record-work", text: /Koach made this motion/
    get record_member_path(@member, votes: "all")
    assert_select ".member-recorded-motion", text: @counter.description, count: 1
    assert_select ".member-recorded-motion", text: @unknown.description, count: 1
    SiteSetting.instance.update!(access_mode: "gated")
    get committee_path(@cda.slug)
    assert_response :success
    assert_not_includes response.body, @counter.description
  end

  test "the resident API links both boards to one meeting and names the board on the ballot" do
    user = User.create!(email_address: "reader@example.test", status: "active")
    _token, secret = ApiAccessToken.issue!(user: user, name: "Reader", expires_in: 1.month)
    headers = { "Authorization" => "Bearer #{secret}" }
    [ @bidc, @cda ].each do |board|
      get "/api/v1/meetings", params: { committee_id: board.id }, headers: headers
      assert_response :success
      assert_equal [ @meeting.id ], response.parsed_body.fetch("data").pluck("id")
    end
    get "/api/v1/officials/#{@member.id}/votes", headers: headers
    assert_response :success
    rows = response.parsed_body.fetch("data").select { |vote| vote.dig("motion", "id") == @counter.id }
    assert_equal @cda.id, rows.sole.dig("motion", "acting_committee", "id")
    get "/api/v1/officials/#{@member.id}", headers: headers
    assert_response :success
    attendance = response.parsed_body.fetch("data").fetch("attendance")
    assert_equal [ [ @bidc.id, 1 ], [ @cda.id, 1 ] ], attendance.map { |row| [ row.dig("committee", "id"), row.fetch("present") ] }.sort
  end

  test "changing the minutes recalculates ownership and a solo BIDC meeting stays on BIDC" do
    assert_equal @cda, @counter.reload.acting_committee
    @minutes.update!(extracted_text: @minutes.extracted_text.sub("5. CDA business.", "5. BIDC business."))
    assert_equal @bidc, @counter.reload.acting_committee
    assert_equal "abstain", @counter.votes.find_by!(member: @member).value
    standalone = @bidc.meetings.create!(body_name: @bidc.name, starts_at: 1.day.ago, detail_page_url: "https://example.test/solo")
    solo = standalone.motions.create!(description: "Authorize a revolving business loan", outcome: "passed")
    get committee_path(@bidc.slug)
    assert_includes response.body, solo.description
    get committee_path(@cda.slug)
    assert_not_includes response.body, solo.description
    assert_not_includes response.body, @counter.description
    assert_select "#recent-work a[href=?]", meeting_path(standalone), count: 0
  end
end
