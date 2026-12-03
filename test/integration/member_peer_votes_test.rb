require "test_helper"
require_relative "../support/peer_votes_setup"

class MemberPeerVotesTest < ActionDispatch::IntegrationTest
  include PeerVotesSetup

  setup { setup_peer_votes }

  test "inspectable fractions use common eligible yes no decisions and separate divided votes" do
    Ai::OpenAiService.stub(:new, ->(*) { flunk "Comparisons must not generate AI" }) do
      get member_path(@member)
      assert_select "#peer-comparisons", count: 0
      compare_url = record_member_path(@member, section: "comparisons")
      get css_select(".profile-record-nav a[href='#{compare_url}']").sole["href"]
      assert_select ".vote-peer-fraction", text: "0 of 1 same"
      assert_select ".vote-all-row strong", text: "67% same"
      assert_select ".vote-all-row small", text: "2 of 3 votes"
      get compare_member_path(@member, peer_id: @peer.id, term: @period.period_key)
      assert_response :success
      assert_select ".member-comparison-result", text: "Same vote on 2 of 3 decisions."
      assert_equal [ @agree.id, @split.id, @both_no.id ].sort, compared_ids.sort
      assert_select "[data-comparison-motion=?]", @split.id, text: /Council: Failed · 1-1/
      %w[Abstain Recused Absent].each do |status|
        assert_select ".member-comparison-method", text: /#{status}/
      end
      assert_select ".member-comparison-method", text: /Not recorded/
      assert_select ".member-comparison-method", text: /Outside documented shared service/
      assert_select ".member-comparison-method", text: /Vote inferred from attendance/
      assert_select ".member-comparison-method", text: /Approve minutes.*Routine procedural motion/m
      refute_match(/majority|minority|independen|\d+%/i, css_select(".member-article").text)

      get compare_member_path(@member, peer_id: @peer.id, term: @period.period_key, subset: "divided")
      assert_select ".member-comparison-result", text: "Same vote on 0 of 1 decisions."
      assert_equal [ @split.id ], compared_ids
      path = record_member_path(@member, term: @period.period_key, section: "comparisons", anchor: "peer-comparisons")
      assert_select "a[href=?]", path
      get path
      assert_select ".vote-peer-fraction", text: "0 of 1 same"
      assert_select ".vote-all-row strong", text: "67% same"
      assert_select ".vote-all-row small", text: "2 of 3 votes"
    end
  end

  test "the majority chart counts each eligible divided decision once and links to inspectable disagreements" do
    others = 7.times.map { |index| Member.create!(name: "Council voter #{index}") }
    # The split fixture starts with a yes from the member and a no from the peer.
    others.each { |person| @split.votes.create!(member: person, value: "no") }
    other_side = comparison_motion("Accept the other bridge proposal", own: "no")
    others.each { |person| other_side.votes.create!(member: person, value: "no") }
    unresolved = comparison_motion("Amend the crossing", peer: "no")
    inferred = @derived.votes.find_by!(member: @peer)
    inferred.update!(value: "no")
    @agree.votes.create!(member: others.first, value: "no", evidence_basis: "attendance_derived")
    get compare_member_path(@member, peer_id: @peer.id)
    assert_select "[data-comparison-motion=?]", @agree.id, text: /2-0 recorded yes\/no/
    get record_member_path(@member, section: "comparisons")
    assert_select ".vote-stat", text: /1 of 2/
    assert_select ".vote-minority-list li", text: /Reject the bridge alternative/
    assert_select ".vote-overview .vote-note", text: /1 split decision with a tie or an uncertain majority/
    assert_select ".vote-issue", text: /#{Regexp.escape(unresolved.description)}/
    assert_select ".vote-issue", text: /Fund bridge landscaping/, count: 0
    get css_select(".vote-difference-link").sole["href"]
    assert_equal [ @split.id, other_side.id, unresolved.id ].sort, compared_ids.sort
    assert_select ".member-comparison-result", text: "Voted differently on 3 of 3 divided decisions."
    @split.votes.find_by!(member: @member).update!(value: "no")
    get record_member_path(@member, section: "comparisons")
    assert_select ".vote-stat", text: /1 of 1/
    assert_select ".vote-minority-list", count: 0
    SiteSetting.create!(access_mode: "gated", singleton_guard: 0)
    get record_member_path(@member, section: "comparisons")
    assert_select ".vote-report", count: 0
    refute_includes response.body, other_side.description
  end

  test "an issue shows the actual action, both sides, and repeated agreement across shared decisions" do
    topic = Topic.create!(name: "Water policy", status: "approved", resident_impact_score: 4)
    colleague = Member.create!(name: "Cameron Shared")
    [ "Discuss water testing", "Consider water rates" ].each do |title|
      item = @comparison_meeting.agenda_items.create!(title: title)
      item.topics << topic
      vote = comparison_motion("Motion to table this item to the upcoming work session", peer: "no", agenda_item: item, outcome: "tabled")
      vote.votes.create!(member: colleague, value: "yes")
    end
    get record_member_path(@member, section: "comparisons")
    assert_select ".vote-issue h3 a[href=?]", topic_path(topic), text: "Water Policy", count: 1
    assert_select ".vote-issue-title", text: "Postpone until the upcoming work session"
    assert_select ".vote-issue-result", text: /Postponed.*2 yes, 1 no/m
    assert_select ".vote-issue details", text: /all 2 split votes shown here.*Cameron Shared/
    assert_select ".vote-peer-examples [data-kind=different]", text: /3 of 3/
    assert_select ".vote-roll", text: /#{@peer.name}/, minimum: 2
  end

  test "new and corrected minutes update the agreement chart without duplicating a rerun" do
    meeting = council_meeting("2025-06-16")
    minutes = meeting.meeting_documents.create!(document_type: "minutes_pdf", source_url: "https://example.test/june-minutes.pdf")
    path = record_member_path(@member, section: "comparisons")
    get path
    assert_select ".vote-all-row strong", text: "67% same"
    [ [ "no", "50% same", "2 of 4 votes" ], [ "yes", "75% same", "3 of 4 votes" ] ].each do |peer_vote, rate, count|
      text = "Bridge repairs. #{@member.name} voted yes. #{@peer.name} voted #{peer_vote}."
      URI.stub(:open, ->(*) { StringIO.new(text) }) { Documents::DownloadJob.perform_now(minutes.id) }
      Documents::PublishText.new(minutes.reload).call(raw_pages: [ text ], page_count: 1, quality: "text", extractor_version: "synthetic_v1")
      ballots = [ { member: @member.name, value: "yes" }, { member: @peer.name, value: peer_vote } ]
      attendance = { voting_members_present: [ @member.name, @peer.name ], voting_members_absent: [], non_voting_staff: [], guests: [] }
      provider = Object.new
      provider.define_singleton_method(:extract_votes) { |*| { motions: [ { description: "Fund bridge repairs", outcome: "passed", votes: ballots } ] }.to_json }
      provider.define_singleton_method(:extract_committee_members) { |*| attendance.to_json }
      Ai::OpenAiService.stub(:new, provider) do
        ExtractVotesJob.perform_now(meeting.id)
        ExtractCommitteeMembersJob.perform_now(meeting.id)
      end
      get path
      assert_select ".vote-all-row strong", text: rate
      assert_select ".vote-all-row small", text: count
    end
    published_ids = meeting.motions.reload.ids
    Ai::OpenAiService.stub(:new, ->(*) { flunk "An unchanged import must reuse the published ballots" }) do
      ExtractVotesJob.perform_now(meeting.id)
      ExtractCommitteeMembersJob.perform_now(meeting.id)
    end
    get path
    assert_equal published_ids, meeting.motions.reload.ids
    assert_select ".vote-all-row small", text: "3 of 4 votes"
    get css_select(".vote-all-row").sole["href"]
    assert_select "[data-comparison-motion=?]", published_ids.sole, text: /Fund bridge repairs/
  end

  test "an amendment and final decision remain distinct while consent and topic links do not multiply votes" do
    item = @comparison_meeting.agenda_items.create!(title: "Bridge construction")
    amendment = comparison_motion("Amend bridge design to preserve the footpath", agenda_item: item, peer: "no")
    @agree.update!(agenda_item: item)
    2.times { |n| item.topics << Topic.create!(name: "Bridge amendment topic #{n}", status: "approved") }
    consent = comparison_motion("Approve consent agenda including three items", agenda_item: item)
    get compare_member_path(@member, peer_id: @peer.id)
    assert_select ".member-comparison-result", text: "Same vote on 2 of 4 decisions."
    assert_equal [ @agree.id, @split.id, @both_no.id, amendment.id ].sort, compared_ids.sort
    assert_select ".member-comparison-method", text: /#{Regexp.escape(consent.description)}.*Routine procedural motion/m
    amendment.update!(description: "Approve minutes as corrected")
    [ [ @member, @peer ], [ @peer, @member ] ].each do |member, peer|
      get compare_member_path(member, peer_id: peer.id)
      assert_select ".member-comparison-result", text: "Same vote on 2 of 3 decisions."
    end
  end

  test "ballot and service corrections recalculate both directions on later reads" do
    get compare_member_path(@member, peer_id: @peer.id)
    assert_select ".member-comparison-result", text: "Same vote on 2 of 3 decisions."
    @split.votes.find_by!(member: @peer).update!(value: "yes")
    get compare_member_path(@member, peer_id: @peer.id)
    assert_select ".member-comparison-result", text: "Same vote on 3 of 3 decisions."
    get compare_member_path(@peer, peer_id: @member.id)
    assert_select ".member-comparison-result", text: "Same vote on 3 of 3 decisions."
    @agree.votes.find_by!(member: @member).update!(value: "recused")
    get compare_member_path(@member, peer_id: @peer.id)
    assert_select ".member-comparison-result", text: "Same vote on 2 of 2 decisions."
    @peer_period.update!(started_on: "2025-06-03")
    get compare_member_path(@member, peer_id: @peer.id)
    assert_select ".member-comparison-result", text: "No comparable votes in this selection."
    assert_select "[data-comparison-motion]", count: 0
  end

  test "topic links and reimport cannot multiply decisions and ambiguous meeting copies stay out of fractions" do
    item = @comparison_meeting.agenda_items.create!(title: "Bridge decision")
    2.times { |n| item.topics << Topic.create!(name: "Bridge issue #{n}", status: "approved", resident_impact_score: 4) }
    @agree.update!(agenda_item: item)
    get compare_member_path(@member, peer_id: @peer.id)
    assert_select ".member-comparison-result", text: "Same vote on 2 of 3 decisions."
    description = @agree.description
    @agree.destroy!
    @agree = comparison_motion(description, agenda_item: item)
    get compare_member_path(@member, peer_id: @peer.id)
    assert_select ".member-comparison-result", text: "Same vote on 2 of 3 decisions."
    assert_includes compared_ids, @agree.id

    duplicate = council_meeting("2025-06-02", committee: nil)
    comparison_motion(description, meeting: duplicate)
    get compare_member_path(@member, peer_id: @peer.id)
    assert_select ".member-comparison-result", text: "No comparable votes in this selection."
    assert_select ".member-comparison-method", text: /multiple imported copies/
    assert_select "[data-comparison-motion]", count: 0
    get member_path(@member, votes: "all")
    assert_select ".member-recorded-motion", text: description, count: 2
  end

  test "gated HTML withholds fractions and evidence after proving the allowed content" do
    path = compare_member_path(@member, peer_id: @peer.id)
    get path
    assert_select ".member-comparison-result", text: "Same vote on 2 of 3 decisions."
    assert_includes response.body, @agree.description
    SiteSetting.create!(access_mode: "gated", singleton_guard: 0)
    get path
    assert_response :success
    assert_select ".member-comparison-result, [data-comparison-motion]", count: 0
    refute_includes response.body, @agree.description
    refute_includes response.body, @outside.description
    assert_equal "private, no-store", response.headers["Cache-Control"]
    get member_path(@member)
    assert_select "#peer-comparisons", count: 0
    get compare_member_path(@member, peer_id: @peer.id, format: :json)
    assert_response :not_acceptable
    refute_includes response.body, @agree.description
  end

  test "verified Google can follow comparison links while a spoofed identity cannot read the evidence" do
    SiteSetting.create!(access_mode: "gated", singleton_guard: 0)
    cache = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    Rails.cache.write(Crawlers::IpRanges.new.cache_key(:google),
      { prefixes: [ "66.249.66.0/27" ], fetched_at: Time.current.to_i })
    headers = { "User-Agent" => "Mozilla/5.0 (compatible; Googlebot/2.1; +http://www.google.com/bot.html)",
      "REMOTE_ADDR" => "66.249.66.1" }
    path = compare_member_path(@member, peer_id: @peer.id, term: @period.period_key)
    get member_path(@member), headers: headers
    comparison_page = record_member_path(@member, section: "comparisons")
    get css_select(".profile-record-nav a[href='#{comparison_page}']").sole["href"], headers: headers
    assert_select "#peer-comparisons a[href=?]", path
    get path, headers: headers
    assert_select ".member-comparison-result", text: "Same vote on 2 of 3 decisions."
    assert_includes response.body, @agree.description
    assert_equal "private, no-store", response.headers["Cache-Control"]
    get path, headers: headers.merge("REMOTE_ADDR" => "198.51.100.42")
    assert_select ".member-comparison-result, [data-comparison-motion]", count: 0
    refute_includes response.body, @agree.description
    get compare_member_path(@member, peer_id: @peer.id, format: :turbo_stream), headers: headers
    assert_response :not_acceptable
    refute_includes response.body, @agree.description
  ensure
    Rails.cache = cache
  end

  private

  def compared_ids
    css_select("[data-comparison-motion]").map { |row| row["data-comparison-motion"].to_i }
  end
end
