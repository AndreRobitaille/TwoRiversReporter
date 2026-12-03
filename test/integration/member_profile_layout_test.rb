require "test_helper"
require_relative "../support/campaign_activity_scenario"

class MemberProfileLayoutTest < ActionDispatch::IntegrationTest
  include CampaignActivityScenario

  setup do
    setup_campaign_activity
    @other = activity_vote(date: Date.new(2025, 6, 2), description: "Keep the public pier accessible")
    @other.motion.agenda_item.topics.clear
  end

  test "the Council roster opens the same profile outside filing season and before a term review exists" do
    travel_to Date.new(2025, 7, 1) do
      @council.committee_memberships.create!(member: @jordan, role: "member", source: "official_roster")
      get committee_path(@council.slug)
      get css_select(".committee-roster a").sole["href"]
      assert_select "article.election-profile h1", text: @jordan.name
      assert_select ".member-profile-office", text: "City Council Member"
      assert_select "#campaign-record .member-term-date", text: "2024 Council campaign"
      assert_select "#campaign-record a.member-term-source"
      assert_select ".member-election-status", count: 0
      assert_select ".council-work #voting-record"
      assert_select ".council-work a[href=?]", record_member_path(@jordan), count: 0
      assert_select ".profile-record-nav [aria-current=page]", text: "Promises"
      comparisons = record_member_path(@jordan, section: "comparisons")
      assert_select ".profile-record-nav a[href=?]", comparisons, text: "Compare votes"
      get css_select(".profile-record-nav a[href='#{record_member_path(@jordan)}']").sole["href"]
      assert_select ".member-full-record #record-work-heading", text: "Work and decisions"
      assert_select ".member-full-record #voting-record h2", text: "Find a vote"
      assert_select ".profile-record-nav [aria-current=page]", text: "Full record"
      assert_select ".profile-record-nav a[href=?]", comparisons, text: "Compare votes"
      assert_select "#council-service-heading", text: "Council service"
      assert_select ".member-service-period a, #formal-cases", count: 0
      decision_path = member_path(@jordan, decision: @other.motion_id, anchor: "profile-decision")
      detail_url = css_select(".record-topic-details turbo-frame").sole["src"]
      get detail_url
      assert_select ".record-topic-entries a[href=?]", decision_path, text: @other.motion.agenda_item.title
      get record_member_path(@jordan)
      get css_select(".profile-record-nav a[href='#{member_path(@jordan)}']").sole["href"]
      assert_select "article.election-profile h1", text: @jordan.name
      get comparisons
      assert_select ".profile-record-nav [aria-current=page]", text: "Compare votes"
      assert_select ".profile-record-nav a[href=?]", record_member_path(@jordan), text: "Full record"
      get decision_path
      assert_select "#profile-decision", text: /Keep the public pier accessible/
      assert_select "#profile-decision a[href=?]", record_member_path(@jordan), text: "Back to full record"
      SiteSetting.create!(access_mode: "gated", singleton_guard: 0)
      get member_path(@jordan)
      assert_select ".gate-card"
      assert_select ".member-term-source, .council-work", count: 0
      get comparisons
      assert_select ".profile-record-nav", text: /Compare votes/, count: 0
    end
  end

  test "the committee roster lands on work and decisions and keeps a multi-board member's work in context" do
    member = Member.create!(name: "Riley Resident")
    committee = Committee.create!(name: "Plan Commission", slug: "plan-commission")
    committee.committee_memberships.create!(member: member, role: "member", source: "official_roster")
    meeting = committee.meetings.create!(body_name: "Plan Commission", starts_at: 1.week.ago,
      detail_page_url: "https://example.test/plan-commission")
    item = meeting.agenda_items.create!(title: "Rezoning the former factory site")
    wording = "Motion made to recommend approval of the rezoning to the City Council."
    meeting.motions.create!(agenda_item: item, description: wording, outcome: "passed").votes.create!(member: member, value: "yes")

    get committee_path(committee.slug)
    get css_select(".committee-roster a").sole["href"]
    assert_response :success
    assert_select "#record-work-heading", text: "Work and decisions"
    assert_select ".member-profile-office", text: "Plan Commission Member"
    assert_select ".profile-record-nav", count: 0
    assert_select "a", text: "See work across all committees", count: 0
    assert_select ".record-scope", count: 0
    assert_select ".record-work [data-record-example=vote] p", text: wording
    assert_select ".record-sidebar #current-committees a[href=?]", committee_path(committee.slug), text: "Plan Commission"
    assert_select ".record-sidebar #council-service-heading", count: 0

    board = Committee.create!(name: "Environmental Advisory Board")
    board.committee_memberships.create!(member: member, role: "chair", source: "official_roster")
    board_meeting = board.meetings.create!(body_name: board.name, starts_at: 2.weeks.ago,
      detail_page_url: "https://example.test/environment")
    board_meeting.motions.create!(description: "Plant trees along the river", outcome: "passed").votes.create!(member: member, value: "yes")
    scoped = member_path(member, committee: committee.slug)
    get scoped
    assert_select ".member-profile-office", text: "Plan Commission Member"
    assert_select ".record-work", text: /Plant trees/, count: 0
    get css_select(".record-topic-details turbo-frame").sole["src"]
    assert_select ".record-topic-entries", text: /recommend approval/
    get scoped
    get css_select(".record-vote-search a").sole["href"]
    assert_select ".member-recorded-motion", text: wording
    assert_select ".member-recorded-motion", text: /Plant trees/, count: 0
    get css_select(".record-archive-return").sole["href"]
    assert_select "#record-work-heading"
    assert_select ".profile-record-nav", count: 0
    get css_select("a").find { |link| link.text == "See work across all committees" }["href"]
    assert_select ".member-profile-office", text: "Serves on 2 committees"
    assert_select ".record-work", text: /Plant trees/
    assert_select ".record-work", text: /recommend approval/
    assert_select ".record-sidebar h2", text: "Choose a committee to see Resident’s work"
    assert_select "#current-committees li", count: 2 do |rows|
      rows.each { |row| assert_equal 1, row.css("a").size }
    end
    get css_select("#current-committees a").find { |link| link.text == board.name }["href"]
    assert_select "title", text: /Riley Resident.*Environmental Advisory Board Chair/
    assert_select ".member-profile-office", text: "Environmental Advisory Board Chair"
    assert_select "#current-committees [aria-current=true]", text: /Environmental Advisory Board/
    assert_select ".member-committee-nav a[href=?]", committee_path(board.slug), text: "#{board.name} roster"
    assert_select ".record-work", text: /Plant trees/
    assert_select ".record-work", text: /recommend approval/, count: 0
    SiteSetting.instance.update!(access_mode: "gated")
    get scoped
    assert_select ".gate-card"
    assert_select ".profile-record-nav", count: 0
    assert_not_includes response.body, wording
  end

  test "the full record keeps related decisions together and expands older work by topic" do
    @water.update!(resident_impact_score: 5)
    activity_vote(date: Date.new(2024, 5, 1), description: "Authorize the water line design")
    activity_vote(date: Date.new(2024, 6, 3), description: "Award the water line contract")
    recent_topics = [ "Street trees", "Rink repairs", "Library lighting" ].map.with_index do |name, index|
      topic = Topic.create!(name: name, status: "approved", resident_impact_score: 3)
      vote = activity_vote(date: Date.new(2025, 6, 10 + index), description: "Approve #{name.downcase}")
      vote.motion.agenda_item.topics = [ topic ]
      topic
    end

    get record_member_path(@jordan)
    assert_response :success
    assert_select ".record-work [data-record-topic]", count: 3
    assert_select ".record-work [data-record-topic] h3", text: "Water Line Renewal", count: 1
    assert_select ".record-work .record-topic-list > li:first-child[data-record-topic=?]", "topic-#{@water.id}"
    assert_select ".record-topic-entries", count: 0
    topic_path = css_select("[data-record-topic='topic-#{@water.id}'] turbo-frame").sole["src"]
    more_path = css_select("turbo-frame#record-more-topics").sole["src"]

    get topic_path, headers: { "Turbo-Frame" => "record-details-topic-#{@water.id}" }
    assert_select "turbo-frame#record-details-topic-#{@water.id} [data-record-example=vote]", count: 2
    assert_select ".record-topic-entries time[datetime=?]", "2024-05-01"
    assert_select ".record-topic-entries time[datetime=?]", "2024-06-03"
    get more_path, headers: { "Turbo-Frame" => "record-more-topics" }
    assert_select "#record-more-topics [data-record-topic=?]", "topic-#{recent_topics.first.id}"

    SiteSetting.instance.update!(access_mode: "gated")
    get topic_path, headers: { "Turbo-Frame" => "record-details-topic-#{@water.id}" }
    assert_select "turbo-frame#record-details-topic-#{@water.id} .gate-card"
    assert_not_includes response.body, "Award the water line contract"
  end

  test "main record precedes complementary campaign context and other votes remain in closed server-rendered disclosure" do
    get member_path(@jordan)
    assert_response :success
    assert_select ".member-profile-primary #voting-record", count: 1
    assert_select "aside.member-profile-sidebar #campaign-record .member-campaign-card", count: 2
    assert_select "details.member-campaign-card > summary", count: 2
    assert_select ".member-campaign-card[open]", count: 0
    assert_select ".member-profile-primary + aside.member-profile-sidebar", count: 1
    assert_select ".member-other-votes[open]", count: 0
    assert_select ".member-other-votes a[href=?]", meeting_path(@other.motion.meeting), text: @other.motion.description
    assert_select "a[href='#campaign-record']", text: "Campaign priorities", count: 1
  end

  test "verified Google receives the same sourced campaign and closed vote content while a spoof stays gated" do
    get member_path(@jordan)
    assert_response :success
    expected = css_select("#campaign-record").sole.text
    SiteSetting.delete_all
    SiteSetting.create!(access_mode: "gated", singleton_guard: 0)
    original_cache = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    Rails.cache.write(Crawlers::IpRanges.new.cache_key(:google), {
      prefixes: [ "66.249.66.0/27" ], fetched_at: Time.current.to_i
    })
    Ai::OpenAiService.stub(:new, ->(*) { flunk "Crawlers must read saved evidence without generation" }) do
      get member_path(@jordan), headers: { "User-Agent" => "Googlebot/2.1", "REMOTE_ADDR" => "66.249.66.1" }
      assert_response :success
      assert_equal expected, css_select("#campaign-record").sole.text
      assert_select "#campaign-record .member-campaign-card a[href=?]", @source.source_url, count: 2
      assert_select ".member-other-votes[open]", count: 0
      assert_select ".member-other-votes a[href=?]", meeting_path(@other.motion.meeting), text: @other.motion.description
      assert_equal "private, no-store", response.headers["Cache-Control"]
      get member_path(@jordan), headers: { "User-Agent" => "Googlebot/2.1", "REMOTE_ADDR" => "198.51.100.42" }
      assert_response :success
      assert_select ".member-profile-sidebar, #campaign-record, .member-other-votes", count: 0
      assert_not_includes response.body, @other.motion.description
      assert_not_includes response.body, "Repair neighborhood water lines."
      assert_select ".gate-card", count: 1
    end
  ensure
    Rails.cache = original_cache if original_cache
  end

  test "additional statements remain in the full evidence disclosure instead of multiplying priority rows" do
    original = @jordan.campaign_statements.first
    3.times do |index|
      extra = original.dup
      extra.sequence = 20 + index
      extra.data = original.data.merge("summary" => "Additional campaign priority #{index + 1}.")
      extra.save!
    end
    get member_path(@jordan)
    assert_response :success
    assert_select "#campaign-record > .member-campaign-list > .member-campaign-issue", count: 1
    assert_select "#campaign-record > .member-campaign-evidence[open]", count: 0
    assert_select "#campaign-record > .member-campaign-evidence > summary", text: "Campaign sources and full statements (5)"
    assert_select "#campaign-record > .member-campaign-evidence .member-campaign-card", count: 5
    assert_select ".member-campaign-card[open]", count: 0
    assert_select ".member-campaign-card a[href=?]", @source.source_url, count: 5
    assert_includes response.body, "Additional campaign priority 3."
  end

  test "a shared topic never pairs an unrelated vote with a campaign position" do
    record = activity_vote(date: Date.new(2025, 9, 15), value: "yes", outcome: "passed",
      agenda_title: "Amount of Sewer Service Charges",
      description: "Adopt the sewer-charge ordinance")
    get member_path(@jordan)
    assert_response :success
    assert_select ".member-profile-primary", text: /Adopt the sewer-charge ordinance/
    assert_select "#campaign-record .member-campaign-position", text: /Repair neighborhood water lines/
    assert_select "#campaign-record", text: /Adopt the sewer-charge ordinance/, count: 0
    assert_select "#campaign-record [data-campaign-vote], #campaign-record .member-campaign-actions", count: 0
    assert_select "#campaign-record a", text: "Follow this issue", count: 0
    assert_select ".member-campaign-issue .member-campaign-evidence, .member-campaign-issue a", count: 0
    assert_select "#campaign-record > .member-campaign-evidence > summary", text: "Campaign sources and full statements (2)"
    assert_select ".member-campaign-issue[name], .member-campaign-card[name]", count: 0
    assert_equal "yes", record.reload.value
  end

  test "every issue heading is visible without vote history and sources appear only at the bottom" do
    data = campaign_response_data
    answer = data.fetch("participants").first.fetch("answers").first
    passage = answer.fetch("passage")
    extra = [ "Promote downtown festivals.", "Improve park access.", "Publish spending reports." ]
    answer["passage"] = ([ passage ] + extra).join(" ")
    extra.each do |quote|
      answer.fetch("statements") << answer.fetch("statements").first.merge("summary" => quote, "supporting_quote" => quote)
    end
    @source.update!(body: @source.body.sub(passage, answer.fetch("passage")))
    analyze_member_campaign(content: data.to_json)
    topics = [ @water ] + %w[tourism parks budget].map { |name| Topic.create!(name: name, status: "approved") }
    stage = Campaigns::MatchTopics.prepare(@source.current_version)
    data = { "matches" => stage.context.fetch("statements").map do |statement|
      topic = topics[statement.fetch("sequence")]
      { "sequence" => statement.fetch("sequence"), "status" => topic ? "matched" : "no_match",
        "topic_ids" => topic ? [ topic.id ] : [], "reason" => "Deterministic navigation fixture." }
    end }
    with_campaign_transport(content: data.to_json) do
      MatchCampaignTopicsJob.perform_now(@source.id, budget_run_id: campaign_budget(stage: stage).id)
    end
    get member_path(@jordan)
    assert_response :success
    assert_select "#campaign-record > .member-campaign-list > .member-campaign-issue", count: 4
    assert_select "#campaign-record .member-campaign-overflow", count: 0
    assert_select ".member-campaign-issue a, .member-campaign-issue .member-campaign-evidence", count: 0
    assert_select "#campaign-record > .member-campaign-evidence .member-campaign-card", count: 5
    assert_select "#campaign-record a[href=?]", @source.source_url, count: 5
  end

  test "repeated statements share issue navigation without losing qualifications or source evidence" do
    data = campaign_response_data
    answer = data.fetch("participants").first.fetch("answers").first
    old_passage = answer.fetch("passage")
    answer["passage"] = "#{old_passage} Only when grants cover the cost."
    duplicate = answer.fetch("statements").first.deep_dup
    duplicate.merge!("summary" => "Repair water lines only when grants cover the cost.",
      "supporting_quote" => answer.fetch("passage"), "conditions" => "Only when grants cover the cost.")
    answer.fetch("statements") << duplicate
    @source.update!(body: @source.body.sub(old_passage, answer.fetch("passage")))
    analyze_member_campaign(content: data.to_json)
    stage = Campaigns::MatchTopics.prepare(@source.current_version)
    matches = { "matches" => stage.context.fetch("statements").map do |statement|
      ids = statement.fetch("sequence") < 2 ? [ @water.id, @related.id ] : []
      { "sequence" => statement.fetch("sequence"), "status" => ids.any? ? "matched" : "no_match",
        "topic_ids" => ids, "reason" => "Repeated water position in the deterministic source." }
    end }
    with_campaign_transport(content: matches.to_json) do
      MatchCampaignTopicsJob.perform_now(@source.id, budget_run_id: campaign_budget(stage: stage).id)
    end
    activity_vote(date: Date.new(2025, 7, 7))
    before = [ CampaignRequest.count, CampaignExtraction.count ]
    Ai::OpenAiService.stub(:new, ->(*) { flunk "Grouping saved evidence must not generate prose" }) do
      2.times { get member_path(@jordan) }
    end
    assert_select ".member-campaign-issue", count: 1
    assert_select "#campaign-record [data-campaign-vote]", count: 0
    assert_select "#campaign-record > .member-campaign-evidence", text: /Repair water lines only when grants cover the cost/
    assert_select ".member-campaign-qualification", text: /only when grants cover the cost/i, count: 0
    assert_select "#campaign-record > .member-campaign-evidence .member-campaign-card", count: 3
    assert_equal before, [ CampaignRequest.count, CampaignExtraction.count ]
  end
end
