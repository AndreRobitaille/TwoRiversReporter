require "test_helper"
require Rails.root.join("db/migrate/20261130160000_add_more_legacy_wordpress_redirects.rb")

class LegacyWordpressRedirectsTest < ActionDispatch::IntegrationTest
  EXPECTED = {
    "/are-we-working-on-the-right-things" => "/committees/city-council",
    "/category/city-council-meeting" => "/committees/city-council",
    "/category/city-council" => "/committees/city-council",
    "/category" => "/committees",
    "/weekly-recap-feb-2-2025" => "/meetings",
    "/airbnb-council-work-session-feb-24-2025" => "/committees/city-council",
    "/should-threats-and-guesses-shape-two-rivers-future" => "/committees/city-council",
    "/city-council-meeting-mar-3-2025" => "/committees/city-council",
    "/city-council-meeting-dec-15-2024" => "/committees/city-council",
    "/another-city-manager-yes-man" => "/committees/city-council",
    "/league-of-women-voters-candidate-forum-2025" => "/committees/city-council",
    "/what-to-expect-at-town-halls" => "/meetings",
    "/should-city-leaders-let-developers-ignore-deadlines" => "/committees/city-council"
  }.freeze

  setup do
    Committee.create!(
      name: "City Council",
      slug: "city-council",
      committee_type: "city",
      status: "active"
    )
    AddMoreLegacyWordpressRedirects.new.migrate(:up)
  end

  test "each former path with a trailing slash redirects once to a public page" do
    EXPECTED.each do |source, destination|
      get "#{source}/"

      assert_response :moved_permanently
      assert_equal destination, response.headers["Location"]

      follow_redirect!
      assert_response :success
      assert_no_noindex
    end
  end

  test "a category path with a query string redirects once to the committee directory" do
    get "/category/?ref=old"

    assert_response :moved_permanently
    assert_equal "/committees", response.headers["Location"]

    follow_redirect!
    assert_response :success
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
