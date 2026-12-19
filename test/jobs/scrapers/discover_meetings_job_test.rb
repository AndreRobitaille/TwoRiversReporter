require "test_helper"
require "minitest/mock"

class Scrapers::DiscoverMeetingsJobTest < ActiveJob::TestCase
  setup do
    @listing = Rails.root.join("test/fixtures/files/city_meetings_listing.html").read
    @since = Time.zone.parse("2027-01-01")
  end

  test "an unchanged city listing still identifies the same meeting and a date cutoff is quiet" do
    ids = discover(@listing)
    assert_equal "Explore Two Rivers Meeting of the Board of Directors", Meeting.find(ids.sole).body_name
    assert_no_difference "Meeting.count" do
      assert_equal ids, discover(@listing)
      assert_empty discover(@listing, since: 1.month.after(@since))
    end
    assert_empty discover('<div class="view-id-calendar"><div class="view-empty">No meetings found</div></div>')
  end

  test "a missing listing or entirely unreadable dates, titles or detail links fail with operator context" do
    [ "<html>Maintenance</html>", '<table class="views-table"><tbody></tbody></table>',
      @listing.sub("views-table", "new-layout"),
      @listing.sub("2027-01-14T09:00:00-06:00", "not a date"), @listing.sub("views-field-title", "renamed"),
      @listing.sub(/href="[^"]+"/, 'href=""') ].each do |html|
      error = assert_raises(Scrapers::DiscoverMeetingsJob::UnrecognizedListing) { discover(html) }
      assert_includes error.message, Scrapers::DiscoverMeetingsJob::MEETINGS_URL
      assert_match(/date, title and detail link/, error.message)
    end
    assert_empty Meeting.all
    assert_no_enqueued_jobs only: Scrapers::ParseMeetingPageJob
  end

  private

  def discover(html, since: @since)
    agent = Mechanize.new
    page = Mechanize::Page.new(URI(Scrapers::DiscoverMeetingsJob::MEETINGS_URL),
      { "content-type" => "text/html" }, html, "200", agent)
    Mechanize.stub(:new, agent) do
      agent.stub(:get, page) { Scrapers::DiscoverMeetingsJob.perform_now(since: since) }
    end
  end
end
