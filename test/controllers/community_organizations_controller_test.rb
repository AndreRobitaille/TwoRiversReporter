require "test_helper"

class CommunityOrganizationsControllerTest < ActionDispatch::IntegrationTest
  test "every club box and card opens a public local profile with an external link" do
    SiteSetting.instance.update!(access_mode: "gated")
    get committees_path
    assert_response :success

    profiles = {
      "kiwanis-club-of-two-rivers" => [ "Kiwanis Club of Two Rivers", /charter in September 2025/, "www.facebook.com" ],
      "rotary-club-of-two-rivers" => [ "Rotary Club of Two Rivers", /student exchanges/, "tworiversrotary.com" ],
      "two-rivers-optimist-club" => [ "Two Rivers Optimist Club", /local scholarships/, "optimist.org" ]
    }

    chart_links = css_select(".committees-diagram-link[href^='/organizations/']").map { |link| link["href"] }
    card_links = css_select("#community-organizations .committees-card").map { |link| link["href"] }
    assert_equal profiles.keys.map { |slug| "/organizations/#{slug}" }, chart_links
    assert_equal chart_links, card_links

    profiles.each do |slug, (name, description, host)|
      get "/organizations/#{slug}"
      assert_response :success
      assert_select "h1", text: name
      assert_select ".committee-intro", text: description
      assert_select ".committee-article a[target='_blank'][rel~='noopener']", count: 1 do |links|
        assert_equal host, URI.parse(links.sole["href"]).host
      end
      assert_select ".committee-directory-nav a[href=?]", committees_path
      assert_select ".committee-roster, .gate-card", count: 0
    end
  end

  test "unknown organization slugs return 404" do
    get "/organizations/unlisted-club"
    assert_response :not_found
  end
end
