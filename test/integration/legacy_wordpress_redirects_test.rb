require "test_helper"
require Rails.root.join("db/migrate/20261130160000_add_more_legacy_wordpress_redirects.rb")

class LegacyWordpressRedirectsTest < ActionDispatch::IntegrationTest
  EXPECTED = {
    "/are-we-working-on-the-right-things" => "/committees/city-council",
    "/category/city-council-meeting" => "/committees/city-council",
    "/category/city-council" => "/committees/city-council",
    "/category" => "/topics",
    "/weekly-recap-feb-2-2025" => "/meetings/archive",
    "/airbnb-council-work-session-feb-24-2025" => "/meetings/357",
    "/should-threats-and-guesses-shape-two-rivers-future" => "/committees/city-council",
    "/city-council-meeting-mar-3-2025" => "/meetings/358",
    "/city-council-meeting-dec-15-2024" => "/meetings/archive/2024/12",
    "/another-city-manager-yes-man" => "/committees/city-council",
    "/league-of-women-voters-candidate-forum-2025" => "/committees/city-council",
    "/what-to-expect-at-town-halls" => "/meetings",
    "/should-city-leaders-let-developers-ignore-deadlines" => "/committees/city-council"
  }.freeze

  setup do
    Committee.find_or_create_by!(slug: "city-council") do |committee|
      committee.name = "City Council"
      committee.committee_type = "city"
      committee.status = "active"
    end
    # The first two IDs are public redirect targets. Assign all three so the database
    # sequence cannot hand the archive fixture one of those same IDs.
    Meeting.create!([
      { id: 357, body_name: "City Council Work Session", starts_at: Time.zone.local(2025, 2, 24, 18),
        detail_page_url: "https://example.com/council/2025-02-24" },
      { id: 358, body_name: "City Council", starts_at: Time.zone.local(2025, 3, 3, 18),
        detail_page_url: "https://example.com/council/2025-03-03" },
      { id: 359, body_name: "City Council", starts_at: Time.zone.local(2024, 12, 16, 18),
        detail_page_url: "https://example.com/council/2024-12-16" }
    ])
    AddMoreLegacyWordpressRedirects.new.migrate(:up)
  end

  test "each former path with a trailing slash redirects once to a public page" do
    EXPECTED.each do |source, destination|
      get "#{source}/"

      assert_response :moved_permanently
      assert_equal destination, response.headers["Location"]

      follow_redirect!
      assert_response :ok
      assert_no_noindex
    end
  end

  test "the category root without a trailing slash redirects to the topics index" do
    get "/category?ref=old"

    assert_response :moved_permanently
    assert_equal "/topics", response.headers["Location"]

    follow_redirect!
    assert_response :ok
    assert_no_noindex
  end

  test "an unknown path returns 404" do
    get "/not-a-former-wordpress-page/"

    assert_response :not_found
  end

  test "a second run leaves an administrator edit in place" do
    source = "/are-we-working-on-the-right-things"
    Redirect.find_by!(source_path: source).update!(destination: "/meetings", status_code: 302)

    AddMoreLegacyWordpressRedirects.new.migrate(:up)

    edited = Redirect.find_by!(source_path: source)
    assert_equal "/meetings", edited.destination
    assert_equal 302, edited.status_code
    assert_equal AddMoreLegacyWordpressRedirects::PATHS.size,
      Redirect.where(source_path: AddMoreLegacyWordpressRedirects::PATHS.keys).count

    get "#{source}/"
    assert_response :found
    assert_equal edited.destination, response.headers["Location"]
    assert_equal edited.status_code, response.status
  end

  private

  def assert_no_noindex
    css_select('meta[name="robots"]').each do |tag|
      assert_no_match(/noindex/i, tag["content"].to_s)
    end
    assert_no_match(/noindex/i, response.headers["X-Robots-Tag"].to_s)
  end
end
