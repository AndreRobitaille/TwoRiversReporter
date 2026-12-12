require "test_helper"
require "vips"

class GeneratedImageDeliveryTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  test "a new meeting recap replaces every thumbnail density without regenerating for readers" do
    meeting = Meeting.create!(body_name: "City Council", starts_at: 1.day.ago,
      detail_page_url: "https://example.org/streets")
    previous_urls = []
    { "packet_analysis" => 60, "minutes_recap" => 200 }.each do |tier, shade|
      headline = "Council approved funding to replace water lines on Main Street"
      meeting.meeting_summaries.create!(summary_type: tier, generation_data: { "headline" => headline })

      with_image_provider(headline, shade) do |original|
        assert_difference -> { meeting.generated_images.count }, 1 do
          2.times { GeneratedImages::GenerateForMeetingJob.perform_now(meeting.id) }
        end
        image = meeting.generated_images.ready.sole
        assert_equal tier, image.source_generation_tier
        urls = check_thumbnails(meetings_path, ".meetings-card-image", shade)
        assert_empty previous_urls & urls.values
        previous_urls = urls.values
        check_original(meeting_path(meeting), image, original)
      end
    end
  end

  test "recurring homepage refresh shares a single original across the lead story and topic thumbnails" do
    topic = Topic.create!(name: "Water lines", status: "approved", reuse_strategy: "canonical",
      lifecycle_status: "active", resident_impact_score: 5, last_activity_at: 1.day.ago)
    headline = "New water lines on Main Street"
    topic.create_topic_briefing!(headline: headline, generation_tier: "full")

    with_image_provider(headline, 120) do |original|
      perform_enqueued_jobs(only: GeneratedImages::GenerateForTopicJob) do
        2.times { GeneratedImages::RefreshHomepageTopicsJob.perform_now }
      end
      image = topic.generated_images.sole
      assert_predicate image, :ready?
      urls = check_thumbnails(topics_path(q: topic.name), ".topics-card-image", 120)
      get root_path
      assert_response :success
      assert_select ".top-story img[fetchpriority=high][width='396'][src=?]", urls.fetch("3x")
      check_original(topic_path(topic), image, original)
    end
  end

  private

  def with_image_provider(headline, shade)
    original = Vips::Image.black(1536, 1024).new_from_image([ shade, 80, 100 ]).write_to_buffer(".jpg")
    provider = Minitest::Mock.new
    provider.expect(:build_generated_image_brief, { "civic_issue" => "Water lines" }) { |args| args[:source_text].include?(headline) }
    provider.expect(:generate_civic_image, { bytes: original, model: "test", size: "1536x1024", format: "jpeg" }) { |args| args[:size] == "1536x1024" }
    GeneratedImages::Config.stub :enabled?, true do
      Ai::OpenAiService.stub(:new, provider) { yield original }
    end
    provider.verify
  end

  def check_thumbnails(path, selector, shade)
    get path
    assert_response :success
    card = css_select(selector).sole
    urls = { "1x" => card["src"] }
    card["srcset"].to_s.split(",").each do |candidate|
      url, density = candidate.split
      urls[density] = url
    end
    (1..3).each do |density|
      get urls.fetch("#{density}x")
      assert_response :success
      assert_equal "image/webp", response.media_type
      rendered = Vips::Image.new_from_buffer(response.body, "")
      assert_equal [ 132 * density, 88 * density ], [ rendered.width, rendered.height ]
      assert_in_delta shade, rendered.getpoint(50, 50).first, 5
    end
    urls
  end

  def check_original(path, image, original)
    get path
    assert_response :success
    assert_select "meta[property='og:image'][content*=?]", image.file.blob.signed_id
    assert_equal original, image.file.download
  end
end
