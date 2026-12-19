require "test_helper"

class MeetingRollCallsTest < ActionDispatch::IntegrationTest
  setup do
    @meeting = Meeting.create!(body_name: "Recreation Board", starts_at: 2.days.ago,
      detail_page_url: "https://example.test/board")
    @section = @meeting.agenda_items.create!(title: "NEW BUSINESS", kind: "item")
    @grant = @meeting.agenda_items.create!(title: "DNR storm water grant")
    @other = @meeting.agenda_items.create!(title: "DNR stewardship grant")
    @motion = @meeting.motions.create!(agenda_item: @section, description: "Support applying for the storm water grant on Lake Trail", outcome: "passed")
    @members = 7.times.map do |index|
      member = Member.create!(name: "Synthetic Resident #{index}")
      @motion.votes.create!(member: member, value: index == 6 ? "no" : "yes")
      member
    end
    @summary = @meeting.meeting_summaries.create!(summary_type: "minutes_recap", generation_data: {
      "headline" => "Two proposals for grants", "item_details" => [
        { "agenda_item_title" => "DNR storm water grant", "vote" => "6-1" },
        { "agenda_item_title" => "DNR stewardship grant" }
      ]
    })
  end

  test "a legacy section shows one open roll call under its own motion, outside either grant" do
    routine = @meeting.motions.create!(description: "Motion to dispense with reading and adjourn")
    routine.votes.create!(member: @members.first, value: "yes")
    get meeting_path(@meeting)
    assert_response :success
    assert_select "#agenda-item-0 .meeting-vote-member, #agenda-item-1 .meeting-vote-member", count: 0
    assert_select ".meeting-recorded-votes", text: /#{@motion.description}/
    assert_select ".meeting-vote-breakdown[open]", count: 1
    assert_select ".meeting-vote-member", count: 7
    @members.each_with_index do |member, index|
      value = index == 6 ? "no" : "yes"
      assert_select ".meeting-vote-row--#{value} a[href=?]", member_path(member), text: member.name, count: 1
    end

    SiteSetting.create!(access_mode: "gated", singleton_guard: 0)
    get meeting_path(@meeting)
    assert_response :success
    assert_select ".meeting-recorded-votes, .meeting-vote-breakdown", count: 0
    assert_not_includes response.body, @motion.description
    @members.each { |member| assert_not_includes response.body, member.name }
    sign_in_as(User.create!(email_address: "board-reader@example.test", status: "active"))
    get meeting_path(@meeting)
    assert_select ".meeting-recorded-votes .meeting-vote-member", count: 7
  end

  test "a rewritten title follows the unique agenda ID and conflicting or foreign IDs never attach the vote to a guess" do
    @motion.update!(agenda_item: @grant)
    @summary.update!(generation_data: { "headline" => "Two grants", "item_details" => [
      { "agenda_item_title" => "Drainage work along Lake Trail", "agenda_item_id" => @grant.id },
      { "agenda_item_title" => @grant.title, "agenda_item_id" => @other.id }
    ] })
    get meeting_path(@meeting)
    assert_select "#agenda-item-0 .meeting-vote-breakdown[open]", count: 1
    assert_select "#agenda-item-1 .meeting-vote-member, .meeting-recorded-votes", count: 0
    assert_select ".meeting-vote-member", count: 7

    [ [ @grant.id, @grant.id ], [ -1, @other.id ] ].each do |ids|
      @summary.update!(generation_data: { "headline" => "Two grants", "item_details" => ids.map { |id|
        { "agenda_item_title" => @grant.title, "agenda_item_id" => id }
      } })
      get meeting_path(@meeting)
      assert_select "#agenda-item-0 .meeting-vote-member, #agenda-item-1 .meeting-vote-member", count: 0
      assert_select ".meeting-recorded-votes .meeting-vote-member", count: 7
    end
  end

  test "two motions under one item identify exactly which proposal each member voted on" do
    @motion.update!(agenda_item: @grant)
    amendment = @meeting.motions.create!(agenda_item: @grant, description: "Amend the project to include a rain garden")
    amendment.votes.create!(member: @members.last, value: "yes")

    get meeting_path(@meeting)
    assert_select "#agenda-item-0 .meeting-vote-breakdown[open]", count: 2 do |calls|
      assert_select calls.first, "summary", text: @motion.description
      assert_select calls.first, ".meeting-vote-row--no a", text: @members.last.name
      assert_select calls.last, "summary", text: amendment.description
      assert_select calls.last, ".meeting-vote-row--yes a", text: @members.last.name
    end
    assert_select "#agenda-item-1 .meeting-vote-member, .meeting-recorded-votes", count: 0
  end

  test "a legacy recap still shows the motion while a withdrawn recap or cancelled meeting does not" do
    @summary.update!(content: "The board reviewed two requests.", generation_data: nil)
    get meeting_path(@meeting)
    assert_select ".meeting-recorded-votes .meeting-vote-member", count: 7
    @summary.update!(evidence_withdrawn_at: Time.current)
    get meeting_path(@meeting)
    assert_not_includes response.body, @motion.description
    @summary.update!(evidence_withdrawn_at: nil)
    @meeting.update!(status: "cancelled")
    get meeting_path(@meeting)
    assert_not_includes response.body, @motion.description
  end
end
