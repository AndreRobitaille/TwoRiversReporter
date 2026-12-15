require "test_helper"
require "minitest/mock"

class MeetingNoticeReconciliationTest < ActionDispatch::IntegrationTest
  setup do
    SiteSetting.instance.update!(access_mode: "open")
    @time = 2.days.from_now.change(hour: 17)
    @body = Committee.create!(name: "City Council")
    @source = "/citycouncil/page/special-41"
    @job = Scrapers::DiscoverMeetingsJob.new
  end

  test "a revised city event keeps its id and agenda and an old import cannot undo it" do
    meeting = import(@time + 15.minutes)
    document = agenda(meeting)
    topic = Topic.create!(name: "Loan review")
    meeting.agenda_items.create!(title: "Review", order_index: 1).topics << topic
    other = import(@time + 30.minutes, url: "/citycouncil/page/special-42")
    another_day = import(@time + 1.day)
    assert_no_difference "Meeting.count" do
      assert_equal meeting.id, import(@time).id
      revised_at = meeting.reload.updated_at
      assert_equal @time, meeting.starts_at
      assert_equal meeting.id, import(@time + 15.minutes).id
      assert_equal meeting.id, import(@time).id
      assert_equal revised_at, meeting.reload.updated_at
    end
    assert_equal [ document.id ], meeting.meeting_documents.pluck(:id)
    assert_equal @time, topic.topic_appearances.sole.appeared_at
    assert_equal @time + 30.minutes, other.reload.starts_at
    assert_equal @time + 1.day, another_day.reload.starts_at
    get meetings_path
    assert_select "a[href=?]", meeting_path(meeting), count: 1
    assert_select "a[href=?]", meeting_path(other), count: 1
  end

  test "reviewed repair rejects a different event or a competing document without touching either" do
    old = import(@time + 15.minutes)
    other = import(@time, url: "/citycouncil/page/special-42")
    agenda(other)
    options = { superseded_id: old.id, canonical_id: other.id, dry_run: false }
    assert_raises(ArgumentError) { Meetings::ReconcileNotices.call(**options) }
    other.update!(detail_page_url: old.detail_page_url)
    agenda(old)
    assert_raises(ArgumentError) { Meetings::ReconcileNotices.call(**options) }
    assert_nil old.reload.superseded_by_id
    assert_nil other.reload.superseded_by_id
  end

  test "repair previews and retains an older empty listing and redirects its URL across reimports" do
    old = import(@time + 15.minutes)
    current = Meeting.create!(committee: @body, starts_at: @time, body_name: @body.name, detail_page_url: old.detail_page_url, status: "upcoming", meeting_type: "regular")
    document = agenda(current)
    get meetings_path
    assert_select "a[href=?]", meeting_path(old)
    assert_select "a[href=?]", meeting_path(current)
    options = { superseded_id: old.id, canonical_id: current.id }
    preview = Meetings::ReconcileNotices.call(**options)
    assert_equal [ old.id, current.id ], preview.fetch(:supersede)
    assert_nil old.reload.superseded_by_id
    assert_no_difference "Meeting.count" do
      assert_equal preview, Meetings::ReconcileNotices.call(**options, dry_run: false)
      assert_empty Meetings::ReconcileNotices.call(**options, dry_run: false)
      assert_equal current.id, import(old.starts_at).id
      assert_equal current.id, import(@time).id
    end
    assert_equal @time + 15.minutes, old.reload.starts_at
    assert_equal current.id, old.superseded_by_id
    assert_equal @time, current.reload.starts_at
    assert_equal [ document.id ], current.meeting_documents.pluck(:id)
    Mechanize.stub(:new, -> { flunk "Superseded details should not be fetched" }) do
      Scrapers::ParseMeetingPageJob.perform_now(old.id)
    end
    [ meetings_path, meetings_path(q: "City Council") ].each do |url|
      get url
      assert_select "a[href=?]", meeting_path(old), count: 0
      assert_select "a[href=?]", meeting_path(current), count: 1
    end
    get meeting_path(old)
    assert_response :moved_permanently
    assert_redirected_to meeting_path(current)
    follow_redirect!
    assert_select "a[href=?]", document.source_url
    get "/sitemap.xml"
    refute_includes response.body, "#{meeting_path(old)}</loc>"
    assert_includes response.body, "#{meeting_path(current)}</loc>"
    get "/api/v1/meetings/#{old.id}", headers: bearer
    assert_equal current.id, response.parsed_body.dig("data", "id")
    travel_to(@time + 10.minutes) do
      get meetings_path
      assert_select "a[href=?]", meeting_path(old), count: 0
      assert_select "a[href=?]", meeting_path(current), count: 1
    end
  end

  test "cancellation immediately withdraws dependent copy and keeps the record through delayed work" do
    event = import(@time)
    document = agenda(event)
    topic = Topic.create!(name: "Interim manager", status: "approved", resident_impact_score: 5, last_activity_at: Time.current)
    previous = import(@time - 7.days, url: "/citycouncil/page/previous")
    previous.agenda_items.create!(title: "Earlier discussion", order_index: 1).topics << topic
    event.agenda_items.create!(title: "Proposed interview", order_index: 1).topics << topic
    briefing = topic.create_topic_briefing!(headline: "Interview tonight", upcoming_headline: "Vote tonight", triggering_meeting: event,
      generation_tier: "full", editorial_content: "Expect an interview", generation_data: {
        editorial_analysis: { current_state: "They will interview tonight", what_to_watch: "Expect a vote tonight" },
        factual_record: [ { date: previous.starts_at.to_date.iso8601, meeting: previous.body_name, event: "Earlier discussion" } ]
      })
    before = briefing.reload.generation_data
    get topic_path(topic)
    assert_select ".topic-watch-quote", text: /Expect a vote tonight/
    assert_select ".topic-story-body", text: /They will interview tonight/
    assert_select ".topic-upcoming-link[href=?]", meeting_path(event)
    etag = response.headers.fetch("ETag")
    get "/api/v1/topics/#{topic.id}", headers: bearer
    assert_equal 1, response.parsed_body.dig("data", "upcoming_count")
    assert_equal event.id, import(@time, url: "/citycouncil/page/canceled-41", name: "City Council - CANCELED").id
    assert_equal "cancelled", event.reload.status
    assert_equal [ document.id ], event.meeting_documents.pluck(:id)
    assert_equal before, briefing.reload.generation_data
    assert briefing.evidence_withdrawn_at
    original = briefing.updated_at
    import(@time)
    assert_equal "cancelled", event.reload.status
    assert_match(/canceled-41/, event.detail_page_url)
    %w[headline_only interim].each do |tier|
      Topics::UpdateTopicBriefingJob.perform_now(topic_id: topic.id, meeting_id: event.id, tier: tier)
    end
    Topics::GenerateTopicBriefingJob.perform_now(topic_id: topic.id, meeting_id: event.id)
    assert_equal original, briefing.reload.updated_at
    get topic_path(topic), headers: { "If-None-Match" => etag }
    assert_response :success
    assert_select ".topic-article-section--upcoming", count: 0
    assert_select ".topic-upcoming-link[href=?]", meeting_path(event), count: 0
    assert_select "a[href=?]", meeting_path(event), text: /canceled/i
    assert_select "a[href=?]", meeting_path(previous)
    refute_match(/interview tonight|vote tonight|expect an interview/i, response.body)
    get meetings_path
    assert_select "a[href=?]", meeting_path(event), text: /canceled/i
    get meeting_path(event)
    assert_select "a[href=?]", document.source_url
    assert_includes response.body, "Meeting canceled."
    get "/api/v1/topics/#{topic.id}", headers: bearer
    assert_equal 0, response.parsed_body.dig("data", "upcoming_count")
    assert_nil response.parsed_body.dig("data", "briefing")
    assert_equal 2, response.parsed_body.dig("data", "appearance_count")
    context = Topics::GenerateTopicBriefingJob.new.send(:build_briefing_context, topic, previous)
    assert_empty context[:upcoming_context]
    assert_equal [ "Earlier discussion" ], context[:recent_raw_context].map { |item| item[:title] }
  end

  test "replay withdraws only dependent briefings and preserves independent future activity" do
    event = import(@time)
    other = import(@time + 1.hour, url: "/citycouncil/page/separate")
    topic = Topic.create!(name: "Recruitment")
    independent = Topic.create!(name: "Independent", status: "approved")
    original = independent.create_topic_briefing!(headline: "Earlier history", generation_tier: "full", triggering_meeting: other)
    event.agenda_items.create!(title: "Interview", order_index: 1).topics << topic
    event.agenda_items.first.topics << independent
    other.agenda_items.create!(title: "Consultant report", order_index: 1).topics << topic
    briefing = topic.create_topic_briefing!(headline: "Interview planned", generation_tier: "full", triggering_meeting: other,
      generation_data: { source_catalog: [ { meeting_id: event.id } ] })
    event.update!(status: "cancelled")
    before = briefing.reload.attributes
    preview = Meetings::ReconcileNotices.call(cancelled_id: event.id)
    assert_equal [ briefing.id ], preview.dig(:withdraw, :briefings).pluck(:briefing_id)
    assert_equal before, briefing.reload.attributes
    assert_equal preview, Meetings::ReconcileNotices.call(cancelled_id: event.id, dry_run: false)
    assert_empty Meetings::ReconcileNotices.call(cancelled_id: event.id, dry_run: false)
    assert_equal original.id, independent.reload.published_topic_briefing.id
    get topic_path(topic)
    assert_select "a.topic-upcoming-link[href=?]", meeting_path(other), count: 1
    assert_select "a.topic-upcoming-link[href=?]", meeting_path(event), count: 0
    assert_select ".transcript-banner a[href=?]", meeting_path(event)
  end

  test "an interim completion arriving after cancellation cannot create the first briefing" do
    event = import(@time)
    topic = Topic.create!(name: "Appointment")
    event.agenda_items.create!(title: "Interview", order_index: 1).topics << topic
    ai = Object.new
    cancel = -> { import(@time, name: "City Council - CANCELED") }
    ai.define_singleton_method(:generate_briefing_interim) do |_context|
      cancel.call
      { "headline" => "Interview still scheduled" }
    end
    Ai::OpenAiService.stub(:new, ai) do
      Topics::UpdateTopicBriefingJob.perform_now(topic_id: topic.id, meeting_id: event.id, tier: "interim")
    end
    assert event.reload.cancelled?
    assert_nil topic.reload.topic_briefing
  end

  test "a removed agenda remains accessible from a canceled meeting under the existing gate" do
    meeting = import(@time)
    document = agenda(meeting)
    bytes = "%PDF-1.4\nOriginal interview agenda"
    document.file.attach(io: StringIO.new(bytes), filename: "agenda.pdf", content_type: "application/pdf")
    document.update!(sha256: Digest::SHA256.hexdigest(bytes), fetched_at: Time.current)
    version = MeetingDocumentVersion.capture!(document)
    get meeting_path(meeting)
    assert_select "a[href=?]", document.source_url
    import(@time, name: "City Council - CANCELED")
    get meeting_path(meeting)
    assert_select "a.meeting-doc-link", text: /Archived agenda/ do |links|
      href = links.first["href"]
      assert_equal rails_blob_path(version.file, only_path: true), href
      get href
      assert_response :redirect
      follow_redirect!
      assert_response :success
      assert_equal bytes, response.body
    end
    SiteSetting.instance.update!(access_mode: "gated")
    get meeting_path(meeting)
    refute_includes response.body, rails_blob_path(version.file, only_path: true)
    refute_includes response.body, document.source_url
  end

  private

  def import(time, url: @source, name: @body.name)
    row = Nokogiri::HTML.fragment(<<~HTML).at("tr")
      <tr>
        <td class="views-field-field-calendar-date"><span content="#{time.iso8601}"></span></td>
        <td class="views-field-title">#{name}</td>
        <td class="views-field-view-node"><a href="#{url}">View Details</a></td>
      </tr>
    HTML
    Meeting.find(@job.send(:process_row, row, 90.days.ago, enqueue_parse_jobs: false))
  end

  def agenda(meeting)
    meeting.meeting_documents.create!(document_type: "agenda_pdf", source_url: "https://example.org/#{meeting.id}.pdf")
  end

  def bearer
    @bearer ||= begin
      user = User.create!(email_address: "reader@example.test", status: "active")
      _, secret = ApiAccessToken.issue!(user: user, name: "Synthetic reader", expires_in: 90.days)
      { "Authorization" => "Bearer #{secret}" }
    end
  end
end
