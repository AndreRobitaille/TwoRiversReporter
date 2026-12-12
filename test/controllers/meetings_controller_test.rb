require "test_helper"
require "base64"

class MeetingsControllerTest < ActionDispatch::IntegrationTest
  IMAGE_BYTES = Base64.decode64("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO0yMjoAAAAASUVORK5CYII=")

  setup do
    @user = User.create!(email_address: "member@example.com", status: "active")
    sign_in_as(@user)

    @meeting = Meeting.create!(
      body_name: "City Council",
      meeting_type: "Regular",
      starts_at: 3.days.ago,
      status: "minutes_posted",
      detail_page_url: "http://example.com/meeting-nav-test"
    )

    # Ongoing topic (2+ appearances)
    @ongoing_topic = Topic.create!(
      name: "downtown tif district",
      status: "approved",
      lifecycle_status: "active",
      last_activity_at: 2.days.ago
    )
    item1 = AgendaItem.create!(meeting: @meeting, title: "TIF Discussion")
    AgendaItemTopic.create!(topic: @ongoing_topic, agenda_item: item1)
    # AgendaItemTopic callback auto-creates a TopicAppearance for this meeting.
    # Add a second appearance on another meeting to make this topic "ongoing".
    other_meeting = Meeting.create!(
      body_name: "City Council", meeting_type: "Regular",
      starts_at: 30.days.ago, status: "minutes_posted",
      detail_page_url: "http://example.com/old-meeting-nav"
    )
    TopicAppearance.create!(
      topic: @ongoing_topic, meeting: other_meeting,
      appeared_at: other_meeting.starts_at, body_name: "City Council",
      evidence_type: "agenda_item"
    )

    # New topic (1 appearance)
    @new_topic = Topic.create!(
      name: "new sidewalk project",
      status: "approved",
      lifecycle_status: "active",
      last_activity_at: 2.days.ago
    )
    item2 = AgendaItem.create!(meeting: @meeting, title: "Sidewalk Plan")
    AgendaItemTopic.create!(topic: @new_topic, agenda_item: item2)
    # AgendaItemTopic callback auto-creates the single TopicAppearance.

    # Blocked topic (should be excluded)
    @blocked_topic = Topic.create!(
      name: "blocked issue",
      status: "blocked",
      lifecycle_status: "active"
    )
    item3 = AgendaItem.create!(meeting: @meeting, title: "Blocked Item")
    AgendaItemTopic.create!(topic: @blocked_topic, agenda_item: item3)
  end

  # --- Index tests ---

  test "index assigns enriched upcoming meetings with topics" do
    upcoming = Meeting.create!(
      body_name: "Plan Commission Meeting",
      meeting_type: "Regular",
      starts_at: 5.days.from_now,
      status: "upcoming",
      detail_page_url: "http://example.com/upcoming-1"
    )
    # Add a topic so it's "enriched"
    topic = Topic.create!(name: "test upcoming topic", status: "approved", lifecycle_status: "active", last_activity_at: 1.day.ago)
    item = AgendaItem.create!(meeting: upcoming, title: "Test")
    AgendaItemTopic.create!(topic: topic, agenda_item: item)

    get meetings_url
    assert_response :success
    assert_includes assigns(:upcoming_enriched), upcoming
  end

  test "index assigns enriched recent meetings with summaries" do
    MeetingSummary.create!(meeting: @meeting, summary_type: "minutes_recap", generation_data: { "headline" => "Test" })
    get meetings_url
    assert_response :success
    assert_includes assigns(:recent_enriched), @meeting
  end

  test "index exposes thin meetings without summaries" do
    get meetings_url
    assert_response :success
    # @meeting has no summary, so it's thin
    assert assigns(:recent_thin).size >= 1
  end

  test "index meeting cards render generated image thumbnails" do
    MeetingSummary.create!(meeting: @meeting, summary_type: "minutes_recap", generation_data: { "headline" => "Test" })
    image = @meeting.generated_images.create!(status: "ready", purpose: "feature", generated_at: Time.current)
    image.file.attach(io: StringIO.new(IMAGE_BYTES), filename: "meeting-card.png", content_type: "image/png")

    get meetings_url
    assert_response :success

    assert_select ".meetings-card .meetings-card-image[src*=?]", "/rails/active_storage/representations/proxy/"
    assert_select ".meetings-card .meetings-card-image[width='132'][height='88'][loading='lazy'][srcset*=' 2x'][srcset*=' 3x']"
    assert_select "h2.section-label", text: "What Happened"
  end

  test "index collapses duplicate upcoming meetings with same date and normalized name" do
    starts_at = 3.days.from_now.change(usec: 0)
    original = Meeting.create!(
      body_name: "Plan Commission Meeting",
      meeting_type: "Regular",
      starts_at: starts_at,
      status: "upcoming",
      detail_page_url: "http://example.com/upcoming-duplicate-original"
    )
    duplicate = Meeting.create!(
      body_name: "Plan Commission Meeting - Cancelled",
      meeting_type: "Regular",
      starts_at: starts_at,
      status: "upcoming",
      detail_page_url: "http://example.com/upcoming-duplicate-cancelled"
    )

    get meetings_url
    assert_response :success

    listed = assigns(:upcoming_enriched) + assigns(:upcoming_thin)
    assert_includes listed, duplicate
    refute_includes listed, original
  end

  test "index collapses duplicate recent meetings with same date and normalized name" do
    starts_at = 3.days.ago.change(usec: 0)
    original = Meeting.create!(
      body_name: "Public Works Committee",
      meeting_type: "Regular",
      starts_at: starts_at,
      status: "held",
      detail_page_url: "http://example.com/recent-duplicate-original"
    )
    duplicate = Meeting.create!(
      body_name: "Public Works Committee Meeting",
      meeting_type: "Regular",
      starts_at: starts_at,
      status: "held",
      detail_page_url: "http://example.com/recent-duplicate-meeting"
    )

    get meetings_url
    assert_response :success

    listed = assigns(:recent_enriched) + assigns(:recent_thin)
    assert_includes listed, original
    refute_includes listed, duplicate
  end

  test "index assigns search_results when q param present" do
    get meetings_url, params: { q: "City Council" }
    assert_response :success
    assert assigns(:search_results).any?
  end

  test "index search_results is nil when no q param" do
    get meetings_url
    assert_response :success
    assert_nil assigns(:search_results)
  end

  test "search paginates canonical cards without per-match or per-agenda queries" do
    meetings = 17.times.map do |i|
      meeting = Meeting.create!(body_name: "Harbor Board", starts_at: (30 + i).days.ago,
        detail_page_url: "https://example.com/harbor/#{i}")
      item = meeting.agenda_items.create!(title: "Dock repair")
      AgendaItemTopic.create!(agenda_item: item, topic: @ongoing_topic)
      meeting.meeting_summaries.create!(summary_type: "minutes_recap", generation_data: { "headline" => "Dock vote #{i}" })
      meeting
    end
    # A match by timestamp alone must not bring an unrelated body into the results.
    Meeting.create!(body_name: "Library Board", starts_at: meetings.first.starts_at,
      detail_page_url: "https://example.com/library")

    queries = []
    subscriber = lambda do |*, payload|
      queries << payload[:sql] if !payload[:cached] && payload[:sql].match?(/FROM "(meetings|meeting_documents|topics|agenda_items)"/)
    end
    ActiveSupport::Notifications.subscribed(subscriber, "sql.active_record") do
      get meetings_path(q: "Harbor Board")
    end
    assert_response :success
    assert_equal meetings.take(15).map { |m| meeting_path(m) }, css_select(".meetings-card").pluck("href")
    assert_select ".meetings-topic-pill", text: @ongoing_topic.name, count: 15
    assert_select ".meetings-card-headline", text: "Dock vote 14"
    assert_operator queries.size, :<, 15, "Search should batch matching identities, documents and topics"

    get meetings_path(q: "Harbor Board", page: 2)
    assert_response :success
    assert_equal meetings.drop(15).map { |m| meeting_path(m) }, css_select(".meetings-card").pluck("href")
  end

  test "show assigns ongoing and new topics" do
    get meeting_url(@meeting)
    assert_response :success

    assert assigns(:ongoing_topics).include?(@ongoing_topic)
    assert assigns(:new_topics).include?(@new_topic)
  end

  test "show assigns newest summary within the highest priority summary type" do
    older = @meeting.meeting_summaries.create!(
      summary_type: "packet_analysis",
      generation_data: { "headline" => "Older packet line." },
      created_at: 2.days.ago,
      updated_at: 2.days.ago
    )
    newer = @meeting.meeting_summaries.create!(
      summary_type: "packet_analysis",
      generation_data: { "headline" => "Newer packet line." },
      created_at: 1.day.ago,
      updated_at: 1.day.ago
    )

    get meeting_url(@meeting)
    assert_response :success

    assert_equal newer, assigns(:summary)
    refute_equal older, assigns(:summary)
  end

  test "show falls back to usable lower tier when higher tier is blank" do
    @meeting.meeting_summaries.create!(summary_type: "minutes_recap", content: "", generation_data: {})
    usable_packet = @meeting.meeting_summaries.create!(summary_type: "packet_analysis", content: "", generation_data: { "headline" => "Packet line" })

    get meeting_url(@meeting)
    assert_response :success

    assert_equal usable_packet, assigns(:summary)
  end

  test "show excludes non-approved topics" do
    get meeting_url(@meeting)
    assert_response :success

    all_topics = assigns(:ongoing_topics) + assigns(:new_topics)
    refute all_topics.include?(@blocked_topic)
  end

  test "show renders only the latest PDF link for each document type" do
    @meeting.meeting_documents.create!(
      document_type: "agenda_pdf",
      source_url: "http://example.com/agenda-old.pdf",
      created_at: 2.days.ago
    )
    @meeting.meeting_documents.create!(
      document_type: "agenda_pdf",
      source_url: "http://example.com/agenda-new.pdf",
      created_at: 1.day.ago
    )

    get meeting_url(@meeting)
    assert_response :success

    assert_select ".meeting-article-docs a", text: /Agenda/, count: 1
    assert_select ".meeting-article-docs a[href='http://example.com/agenda-new.pdf']", count: 1
    assert_select ".meeting-article-docs a[href='http://example.com/agenda-old.pdf']", count: 0
  end

  test "show renders topic doors on agenda items" do
    # Need a summary with item_details matching an agenda item to trigger doors
    MeetingSummary.create!(
      meeting: @meeting,
      summary_type: "minutes_recap",
      generation_data: {
        "headline" => "Test",
        "item_details" => [
          { "agenda_item_title" => "TIF Discussion", "summary" => "Discussed TIF" },
          { "agenda_item_title" => "Sidewalk Plan", "summary" => "Discussed sidewalks" }
        ]
      }
    )
    get meeting_url(@meeting)
    assert_response :success

    assert_select ".meeting-topic-door", count: 2
    assert_select ".meeting-related-topics", count: 0
  end

  test "show retains approved topic navigation when communications have no agenda detail card" do
    SiteSetting.create!(access_mode: "gated", singleton_guard: 0)
    MeetingSummary.create!(meeting: @meeting, summary_type: "minutes_recap", generation_data: {
      "headline" => "Council received resident concerns",
      "public_input" => [ { "type" => "communication", "speaker" => "Councilmember",
        "summary" => "Residents raised concerns about the sidewalk proposal." } ],
      "item_details" => [ { "agenda_item_title" => "TIF Discussion", "summary" => "Discussed TIF" } ]
    })

    get meeting_url(@meeting)
    assert_response :success
    assert_select ".meeting-topic-door[href=?]", topic_path(@ongoing_topic), count: 1
    assert_select ".meeting-related-topics .meeting-topic-door[href=?]", topic_path(@new_topic), count: 1
    assert_select ".meeting-related-topics a[href=?]", topic_path(@ongoing_topic), count: 0
    assert_select "a[href=?]", topic_path(@blocked_topic), count: 0

    get topic_url(@new_topic)
    assert_response :success
    get meeting_url(@meeting)
    assert_select ".meeting-related-topics a[href=?]", topic_path(@new_topic), count: 1

    reset!
    get meeting_url(@meeting)
    assert_response :success
    assert_select ".meeting-related-topics", count: 0
    assert_select ".meeting-topic-door", count: 0
  end

  test "show excludes structured section topics from substantive topic display" do
    meeting = Meeting.create!(
      body_name: "City Council",
      meeting_type: "Regular",
      starts_at: 2.days.ago,
      status: "minutes_posted",
      detail_page_url: "http://example.com/section-topic"
    )

    section_topic = Topic.create!(name: "section topic", status: "approved", lifecycle_status: "active", last_activity_at: 1.day.ago)
    flat_topic = Topic.create!(name: "flat topic", status: "approved", lifecycle_status: "active", last_activity_at: 1.day.ago)

    section = meeting.agenda_items.create!(title: "NEW BUSINESS", kind: "section", order_index: 1)
    flat = meeting.agenda_items.create!(title: "Water Utility Update", order_index: 2)
    AgendaItemTopic.create!(topic: section_topic, agenda_item: section)
    AgendaItemTopic.create!(topic: flat_topic, agenda_item: flat)

    get meeting_url(meeting)
    assert_response :success

    assert assigns(:has_substantive_topic_content)
    assert_includes assigns(:ongoing_topics) + assigns(:new_topics), flat_topic
    refute_includes assigns(:ongoing_topics) + assigns(:new_topics), section_topic
  end

  test "show preserves legacy flat agenda topics without kind metadata" do
    meeting = Meeting.create!(
      body_name: "City Council",
      meeting_type: "Regular",
      starts_at: 2.days.ago,
      status: "minutes_posted",
      detail_page_url: "http://example.com/legacy-flat-topic"
    )

    legacy_topic = Topic.create!(name: "legacy flat topic", status: "approved", lifecycle_status: "active", last_activity_at: 1.day.ago)
    legacy_item = meeting.agenda_items.create!(title: "Legacy Water Update", order_index: 1)
    AgendaItemTopic.create!(topic: legacy_topic, agenda_item: legacy_item)

    get meeting_url(meeting)
    assert_response :success

    assert_includes assigns(:ongoing_topics) + assigns(:new_topics), legacy_topic
  end

  test "show does not count structural-only appearances when splitting ongoing topics" do
    meeting = Meeting.create!(
      body_name: "City Council",
      meeting_type: "Regular",
      starts_at: 2.days.ago,
      status: "minutes_posted",
      detail_page_url: "http://example.com/ongoing-structural-only"
    )

    topic = Topic.create!(name: "storm water", status: "approved", lifecycle_status: "active", last_activity_at: 1.day.ago)
    section_item = meeting.agenda_items.create!(title: "NEW BUSINESS", kind: "section", order_index: 1)
    substantive_item = meeting.agenda_items.create!(title: "Storm Water Grant", order_index: 2)
    AgendaItemTopic.create!(topic: topic, agenda_item: substantive_item)
    AgendaItemTopic.create!(topic: topic, agenda_item: section_item)

    get meeting_url(meeting)
    assert_response :success

    assert_includes assigns(:new_topics), topic
    refute_includes assigns(:ongoing_topics), topic
  end

  test "show matches summary item to child agenda item using section context" do
    meeting = Meeting.create!(
      body_name: "City Council",
      meeting_type: "Regular",
      starts_at: 2.days.ago,
      status: "minutes_posted",
      detail_page_url: "http://example.com/show-context-match"
    )

    new_business = AgendaItem.create!(meeting: meeting, title: "NEW BUSINESS", kind: "section", order_index: 1)
    consent = AgendaItem.create!(meeting: meeting, title: "CONSENT AGENDA", kind: "section", order_index: 2)
    target_item = AgendaItem.create!(meeting: meeting, title: "Resolution", kind: "item", parent: new_business, order_index: 3)
    other_item = AgendaItem.create!(meeting: meeting, title: "Resolution", kind: "item", parent: consent, order_index: 4)
    target_member = Member.create!(name: "Target Member")
    other_member = Member.create!(name: "Other Member")
    target_motion = Motion.create!(meeting: meeting, agenda_item: target_item, description: "Approve resolution", outcome: "passed")
    other_motion = Motion.create!(meeting: meeting, agenda_item: other_item, description: "Approve consent resolution", outcome: "passed")
    Vote.create!(motion: target_motion, member: target_member, value: "yes")
    Vote.create!(motion: other_motion, member: other_member, value: "yes")

    MeetingSummary.create!(
      meeting: meeting,
      summary_type: "minutes_recap",
      generation_data: {
        "headline" => "Test",
        "item_details" => [
          {
            "agenda_item_title" => "NEW BUSINESS Resolution",
            "summary" => "Passed.",
            "decision" => "Passed",
            "vote" => "All aye"
          }
        ]
      }
    )

    get meeting_url(meeting)
    assert_response :success

    assert_select ".meeting-vote-member", text: "Target Member"
    assert_select ".meeting-vote-member", text: "Other Member", count: 0
  end

  test "show renders document links in header" do
    get meeting_url(@meeting)
    assert_response :success

    assert_select ".meeting-article-docs"
  end

  test "show renders feature image and generated og image" do
    image = @meeting.generated_images.create!(status: "ready", purpose: "feature", generated_at: Time.current)
    image.file.attach(io: StringIO.new(IMAGE_BYTES), filename: "meeting-feature.png", content_type: "image/png")

    get meeting_url(@meeting)
    assert_response :success

    assert_select ".meeting-feature-image img[alt=?]", "Illustration for City Council"
    assert_select ".meeting-feature-image img[src*=?]", "/rails/active_storage/representations/proxy/"
    assert_select ".meeting-feature-image img[width=?][height=?]", "800", "533"
    assert_select ".meeting-feature-image .generated-image-cutline", text: /AI image/
    assert_select "meta[property='og:image']", count: 1
    assert_match(%r{\Ahttps?://}, css_select("meta[property='og:image']").first["content"])
    assert_includes css_select("meta[property='og:image']").first["content"], "/rails/active_storage/"
    assert_select "meta[property='og:image:alt']", count: 1
    assert_includes css_select("meta[property='og:image:alt']").first["content"], "Illustration for City Council"
    assert_select "meta[property='og:image:width'][content='1536']", count: 1
    assert_select "meta[property='og:image:height'][content='1024']", count: 1
  end

  test "show identifies uploaded source images without claiming AI generation" do
    image = @meeting.generated_images.create!(status: "ready", purpose: "feature", source_generation_tier: "admin_upload", admin_override: true, generated_at: Time.current)
    image.file.attach(io: StringIO.new(IMAGE_BYTES), filename: "official-map.png", content_type: "image/png")

    get meeting_url(@meeting)

    assert_response :success
    assert_select ".meeting-feature-image .generated-image-cutline", text: "Uploaded image"
    assert_select ".meeting-feature-image img.generated-image-upload", count: 1
    assert_select ".meeting-feature-image .generated-image-cutline", text: /AI image/, count: 0
  end

  test "show handles blank body_name with generated image" do
    meeting = Meeting.create!(
      body_name: nil,
      meeting_type: "Regular",
      starts_at: 2.days.ago,
      status: "minutes_posted",
      detail_page_url: "http://example.com/blank-body-name"
    )
    image = meeting.generated_images.create!(status: "ready", purpose: "feature", generated_at: Time.current)
    image.file.attach(io: StringIO.new(IMAGE_BYTES), filename: "blank-body-name.png", content_type: "image/png")

    get meeting_url(meeting)
    assert_response :success

    assert_select ".meeting-article-title", text: "Meeting"
    assert_select ".meeting-feature-image img[alt=?]", "Illustration for Meeting"
    assert_select ".meeting-feature-image .generated-image-cutline", text: /AI image/
    assert_select "meta[property='og:image']", count: 1
    assert_select "meta[property='og:image:alt']", count: 1
  end

  test "show falls back when no generated image exists" do
    get meeting_url(@meeting)
    assert_response :success

    assert_select ".meeting-feature-image", count: 0
    assert_select "meta[property='og:image'][content$='/og-image.png']", count: 1
    assert_select "meta[property='og:image:width'][content='1200']", count: 1
    assert_select "meta[property='og:image:height'][content='630']", count: 1
  end

  test "show exposes split share payloads in the view" do
    meeting = Meeting.create!(
      body_name: "City Council Meeting",
      meeting_type: "Regular",
      starts_at: 2.days.ago,
      status: "minutes_posted",
      detail_page_url: "http://example.com/share-split"
    )
    MeetingSummary.create!(
      meeting: meeting,
      summary_type: "minutes_recap",
      generation_data: {
        "headline" => "Council discussed the lakefront rezone.",
        "highlights" => [
          { "text" => "Council approved the lakefront rezone after debate.", "vote" => "6-3" },
          { "text" => "Council discussed the lakefront rezone." }
        ]
      }
    )

    get meeting_url(meeting)
    assert_response :success

    wrapper = css_select(".share-wrapper").first
    assert wrapper

    copy_text = wrapper["data-share-copy-text-value"]
    facebook_text = wrapper["data-share-facebook-text-value"]
    summary = meeting.meeting_summaries.first

    assert copy_text.present?
    assert facebook_text.present?
    # share_text/facebook_share_text now consult gated_for_visitor?, a
    # controller-scoped helper_method — ApplicationController.helpers is a
    # detached proxy with no controller behind it, so route through the
    # view context of the controller that actually served this request.
    view_context = @controller.view_context
    assert_equal view_context.share_text(meeting, summary), copy_text
    assert_equal view_context.facebook_share_text(meeting, summary), facebook_text
    assert_not_equal copy_text, facebook_text
  end

  test "show assigns summary with generation_data" do
    summary = MeetingSummary.create!(
      meeting: @meeting,
      summary_type: "minutes_recap",
      generation_data: { "headline" => "Test headline" }
    )

    get meeting_url(@meeting)
    assert_response :success
    assert_equal summary, assigns(:summary)
  end

  test "show assigns nil summary when none exists" do
    get meeting_url(@meeting)
    assert_response :success
    assert_nil assigns(:summary)
  end

  test "show renders headline from generation_data" do
    MeetingSummary.create!(
      meeting: @meeting,
      summary_type: "minutes_recap",
      generation_data: { "headline" => "Council approved the budget 5-2." }
    )

    get meeting_url(@meeting)
    assert_response :success

    assert_select ".meeting-article-lede", text: /Council approved the budget/
  end

  test "show renders empty state when no summary exists" do
    get meeting_url(@meeting)
    assert_response :success

    assert_select ".section-empty", text: "No summary available for this meeting yet."
  end

  test "show renders legacy markdown when no generation_data" do
    MeetingSummary.create!(
      meeting: @meeting,
      summary_type: "minutes_recap",
      content: "## Old Recap\n\nThis is the old markdown."
    )

    get meeting_url(@meeting)
    assert_response :success

    assert_select ".meeting-legacy-recap"
  end

  test "index search matches on body_name" do
    get meetings_url, params: { q: "City Council" }
    assert_response :success
    assert assigns(:search_results).include?(@meeting)
  end

  test "index search matches on topic name" do
    get meetings_url, params: { q: "downtown tif" }
    assert_response :success
    assert assigns(:search_results).include?(@meeting)
  end

  test "index search matches on year" do
    year = @meeting.starts_at.year.to_s
    get meetings_url, params: { q: year }
    assert_response :success
    assert assigns(:search_results).include?(@meeting)
  end

  test "index search matches on month name" do
    month = @meeting.starts_at.strftime("%B").downcase
    get meetings_url, params: { q: month }
    assert_response :success
    assert assigns(:search_results).include?(@meeting)
  end

  test "index search returns empty for no matches" do
    get meetings_url, params: { q: "xyznonexistent999" }
    assert_response :success
    assert assigns(:search_results).empty?
  end

  # --- Index view integration tests ---

  test "index renders Coming Up when enriched upcoming exist" do
    upcoming = Meeting.create!(
      body_name: "City Council Meeting",
      meeting_type: "Regular",
      starts_at: 3.days.from_now,
      status: "upcoming",
      detail_page_url: "http://example.com/upcoming-render"
    )
    topic = Topic.create!(name: "render test topic", status: "approved", lifecycle_status: "active", last_activity_at: 1.day.ago)
    item = AgendaItem.create!(meeting: upcoming, title: "Test")
    AgendaItemTopic.create!(topic: topic, agenda_item: item)

    get meetings_url
    assert_response :success
    assert_select ".section-label", text: "Coming Up"
  end

  test "index renders What Happened when enriched recent exist" do
    MeetingSummary.create!(meeting: @meeting, summary_type: "minutes_recap", generation_data: { "headline" => "Test" })
    get meetings_url
    assert_response :success
    assert_select ".section-label", text: "What Happened"
  end

  test "index shows empty note when no enriched upcoming" do
    get meetings_url
    assert_response :success
    assert_empty assigns(:upcoming_enriched)
  end

  test "index renders headline in recent card" do
    MeetingSummary.create!(
      meeting: @meeting,
      summary_type: "minutes_recap",
      generation_data: { "headline" => "Big news from council" }
    )
    get meetings_url
    assert_response :success
    assert_select ".meetings-card-headline", text: /Big news from council/
  end

  test "index renders agenda preview headline in upcoming card" do
    upcoming = Meeting.create!(
      body_name: "Environmental Advisory Board Meeting",
      meeting_type: "Regular",
      starts_at: 3.days.from_now,
      status: "upcoming",
      detail_page_url: "http://example.com/upcoming-headline"
    )

    MeetingSummary.create!(
      meeting: upcoming,
      summary_type: "agenda_preview",
      generation_data: { "headline" => "Board will focus on shoreline clean-up and outreach updates." }
    )

    get meetings_url
    assert_response :success
    assert_select ".meetings-card-headline", text: /Board will focus on shoreline clean-up and outreach updates/
  end

  test "index renders topic pills on upcoming card" do
    upcoming = Meeting.create!(
      body_name: "City Council Meeting",
      meeting_type: "Regular",
      starts_at: 3.days.from_now,
      status: "upcoming",
      detail_page_url: "http://example.com/upcoming-pills"
    )
    topic = Topic.create!(
      name: "test pill topic",
      status: "approved",
      lifecycle_status: "active",
      last_activity_at: 1.day.ago
    )
    item = AgendaItem.create!(meeting: upcoming, title: "Test Item")
    AgendaItemTopic.create!(topic: topic, agenda_item: item)

    get meetings_url
    assert_response :success
    assert_select ".meetings-topic-pill", text: "test pill topic"
  end

  test "index search shows helpful empty state" do
    get meetings_url, params: { q: "absolutelynothingtofind" }
    assert_response :success
    assert_select ".meetings-search-empty"
    assert_select ".meetings-search-hint"
  end

  test "index search replaces zones with results" do
    get meetings_url, params: { q: "City Council" }
    assert_response :success
    assert_select ".section-label", text: "Results"
    refute_select ".section-label", text: "Coming Up"
    refute_select ".section-label", text: "What Happened"
  end

  # --- Summary fallback chain tests ---

  test "assigns @summary from agenda_preview when no higher-tier summary exists" do
    @meeting.meeting_summaries.create!(
      summary_type: "agenda_preview",
      generation_data: { "headline" => "Agenda preview headline", "source_type" => "agenda" }
    )

    get meeting_url(@meeting)
    assert_response :success
    assert_equal "agenda_preview", assigns(:summary).summary_type
  end

  test "prefers packet_analysis over agenda_preview" do
    @meeting.meeting_summaries.create!(
      summary_type: "agenda_preview",
      generation_data: { "headline" => "Agenda preview", "source_type" => "agenda" }
    )
    @meeting.meeting_summaries.create!(
      summary_type: "packet_analysis",
      generation_data: { "headline" => "Packet analysis", "source_type" => "packet" }
    )

    get meeting_url(@meeting)
    assert_response :success
    assert_equal "packet_analysis", assigns(:summary).summary_type
  end

  test "prefers minutes_recap over agenda_preview" do
    @meeting.meeting_summaries.create!(
      summary_type: "agenda_preview",
      generation_data: { "headline" => "Agenda preview" }
    )
    @meeting.meeting_summaries.create!(
      summary_type: "minutes_recap",
      generation_data: { "headline" => "Minutes" }
    )

    get meeting_url(@meeting)
    assert_response :success
    assert_equal "minutes_recap", assigns(:summary).summary_type
  end

  test "renders agenda preview banner when summary source_type is agenda and meeting is in future" do
    @meeting.update!(starts_at: 1.day.from_now)
    @meeting.meeting_summaries.create!(
      summary_type: "agenda_preview",
      generation_data: { "headline" => "H", "source_type" => "agenda", "highlights" => [], "public_input" => [], "item_details" => [] }
    )

    get meeting_url(@meeting)
    assert_response :success
    assert_match(/hasn.t happened yet/i, response.body)
  end

  test "renders agenda preview banner with minutes-pending message when meeting is past" do
    @meeting.update!(starts_at: 1.day.ago)
    @meeting.meeting_summaries.create!(
      summary_type: "agenda_preview",
      generation_data: { "headline" => "H", "source_type" => "agenda", "highlights" => [], "public_input" => [], "item_details" => [] }
    )

    get meeting_url(@meeting)
    assert_response :success
    assert_match(/minutes have not yet been published/i, response.body)
  end

  test "does not render agenda preview banner for packet summary" do
    @meeting.meeting_summaries.create!(
      summary_type: "packet_analysis",
      generation_data: { "headline" => "H", "source_type" => "packet", "highlights" => [], "public_input" => [], "item_details" => [] }
    )

    get meeting_url(@meeting)
    assert_response :success
    refute_match(/Preview based on the posted agenda/, response.body)
  end
  test "same committee event with cancellation appears once in index and search and redirects old links" do
    committee = Committee.create!(name: "Environmental Advisory Board")
    starts_at = 2.days.ago.change(usec: 0)
    original = Meeting.create!(committee: committee, starts_at: starts_at,
      body_name: "EAB Original Name", detail_page_url: "https://example.com/eab")
    cancelled = Meeting.create!(committee: committee, starts_at: starts_at,
      body_name: "Environmental Advisory Board - CANCELED - No quorum", detail_page_url: "https://example.com/eab-cancelled")
    [ original, cancelled ].each do |meeting|
      meeting.meeting_summaries.create!(summary_type: "agenda_preview", generation_data: { "headline" => "STALE planned business canary" })
      meeting.meeting_documents.create!(document_type: "agenda_pdf", source_url: "https://example.com/eab.pdf")
    end
    cancelled.update!(body_name: "Environmental Advisory Board", status: "held")
    get meeting_url(original)
    assert_response :success
    assert_includes response.body, "STALE planned business canary"
    cancelled.update!(body_name: "Environmental Advisory Board - CANCELED - No quorum")

    get meetings_url
    listed = assigns(:recent_enriched) + assigns(:recent_thin)
    assert_includes listed, cancelled
    refute_includes listed, original
    assert_select ".meetings-card", text: /Meeting canceled — no quorum/

    get meetings_url, params: { q: "EAB Original Name" }
    assert_equal [ cancelled.id ], assigns(:search_results).map(&:id)
    get meeting_url(original)
    assert_response :moved_permanently
    assert_redirected_to meeting_url(cancelled)
    get meeting_url(cancelled)
    assert_response :success
    assert_nil assigns(:summary)
    refute_includes response.body, "STALE planned business canary"
    assert_select ".transcript-banner", text: /Meeting canceled — no quorum/
    assert Meeting.exists?(original.id)
    assert_equal 2, MeetingDocument.where(meeting_id: [ original.id, cancelled.id ]).count
  end
end
