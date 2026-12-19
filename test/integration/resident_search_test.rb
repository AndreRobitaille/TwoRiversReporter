require "test_helper"

class ResidentSearchTest < ActionDispatch::IntegrationTest
  setup do
    @meeting = Meeting.create!(body_name: "Recreation Board", starts_at: 3.days.ago,
      detail_page_url: "https://example.test/boat")
    @item = @meeting.agenda_items.create!(title: "26-191 Harbor pier repairs")
    @topic = Topic.create!(name: "Waterfront improvements", status: "approved")
    @topic.topic_aliases.create!(name: "Harbor pier")
    @item.topics << @topic
    @other = Topic.create!(name: "Annual budget", description: "Includes harbor pier work", status: "approved")
    @meeting.meeting_documents.create!(document_type: "packet_pdf", extracted_text: "Replacement of the flat roof near the marina")
    @blocked = Topic.create!(name: "Unpublished boathouse", status: "blocked")
    @item.topics << @blocked
  end

  test "the site search prioritizes an alias over descriptions, shows its source and connects agenda matches to topics" do
    get topics_path(q: "Harbor pier")
    assert_response :success
    assert_select "header a[aria-label='Search topics and meetings'][href=?]", topics_path(anchor: "q")
    assert_equal [ @topic.name, @other.name ], css_select(".topics-card-name").map(&:text)
    assert_select ".topics-card[href=?] .search-source", topic_path(@topic), text: /harbor pier/i
    assert_select ".topics-card[href=?] .search-source", topic_path(@other), text: /description/i
    assert_select ".search-meeting-result", count: 1 do
      assert_select "a[href=?]", meeting_path(@meeting), text: /Recreation Board/
      assert_select ".search-source", text: /Agenda item/
      assert_select "a[href=?]", topic_path(@topic)
    end
    assert_operator response.body.index("topics-card-name"), :<, response.body.index("search-meeting-result")
    assert_not_includes response.body, @blocked.name
  end

  test "agenda number and document-only searches show the evidence even without a topic name match" do
    newer = Meeting.create!(body_name: "Budget Review", starts_at: 1.day.ago,
      detail_page_url: "https://example.test/budget")
    newer.meeting_documents.create!(document_type: "minutes_pdf", extracted_text: "Mentioned 26-191")
    get topics_path(q: "26-191"), headers: { "ACCEPT" => "*/*" }
    assert_equal [ meeting_path(@meeting), meeting_path(newer) ], css_select(".search-meeting-result h3 a").pluck("href")
    assert_select ".topics-card", count: 0
    assert_select ".search-meeting-result", text: /26-191 Harbor pier repairs/
    assert_select ".search-meeting-result a[href=?]", topic_path(@topic)
    get meetings_path(q: "26-191")
    assert_select ".meetings-card[href=?]", meeting_path(@meeting)
    get topics_path(q: "flat roof")
    assert_select ".search-meeting-result .search-source", text: /Packet/
    assert_select ".search-meeting-result a[href=?]", meeting_path(@meeting)
    assert_not_includes response.body, "near the marina"
    assert_not_includes response.body, "Try a different spelling"
    get topics_path(q: "boathouse")
    assert_select ".topics-card, .search-meeting-result", count: 0
    assert_includes response.body, "Try a different spelling"
  end

  test "meeting support is bounded and leads to the full canonical meeting search" do
    extra = 5.times.map do |i|
      Meeting.create!(body_name: "Recreation Board", starts_at: (4 + i).days.ago,
        detail_page_url: "https://example.test/boat-#{i}")
    end
    get topics_path(q: "Recreation")
    assert_equal [ @meeting, *extra.first(2) ].map { |m| meeting_path(m) },
      css_select(".search-meeting-result h3 a").pluck("href")
    assert_select "a[href=?]", meetings_path(q: "Recreation")
    get meetings_path(q: "Recreation")
    assert_select ".meetings-card", count: 6
  end

  test "a gated search never adds a third topic through meeting links or reveals a private headline" do
    topics = 3.times.map do |i|
      Topic.create!(name: "Boating choice #{i}", status: "approved").tap { |topic| @item.topics << topic }
    end
    topics.last.create_topic_briefing!(headline: "Zirconcanary proposal", generation_tier: "headline_only")
    get topics_path(q: "Boating")
    assert_select ".search-meeting-result a[href=?]", topic_path(topics.last)
    get topics_path(q: "Zirconcanary")
    assert_select ".topics-card[href=?]", topic_path(topics.last)
    SiteSetting.create!(access_mode: "gated", singleton_guard: 0)
    [ 1, 2 ].each do |page|
      get topics_path(q: "Boating", page: page)
      assert_equal topics.first(2).map(&:name), css_select(".topics-card-name").map(&:text)
      assert_select ".search-meeting-result h3 a[href=?]", meeting_path(@meeting)
      assert_select "a[href=?]", topic_path(topics.last), count: 0
      assert_not_includes response.body, topics.last.name
      assert_not_includes response.body, "Zirconcanary"
    end
    get topics_path(q: "Zirconcanary")
    assert_select ".topics-card, .search-meeting-result", count: 0
    get topics_path(q: "Boating", format: :turbo_stream)
    assert_empty response.body.strip
  end
end
