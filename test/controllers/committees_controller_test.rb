require "test_helper"

class CommitteesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = User.create!(email_address: "member@example.com", status: "active")
    sign_in_as(@user)

    @council = Committee.create!(
      name: "City Council",
      slug: "city-council",
      committee_type: "city",
      status: "active",
      description: "The legislative body of the city."
    )
    @plan_commission = Committee.create!(
      name: "Plan Commission",
      slug: "plan-commission",
      committee_type: "city",
      status: "active",
      description: "Reviews zoning changes."
    )
    @nonprofit = Committee.create!(
      name: "Explore Two Rivers",
      slug: "explore-two-rivers",
      committee_type: "tax_funded_nonprofit",
      status: "active"
    )
    @dormant_empty = Committee.create!(
      name: "Old Board",
      slug: "old-board",
      committee_type: "city",
      status: "dormant"
    )

    @council_member = Member.create!(name: "Jane Smith")
    CommitteeMembership.create!(
      committee: @council,
      member: @council_member,
      role: "chair",
      source: "admin_manual"
    )
    @plan_member = Member.create!(name: "Bob Jones")
    CommitteeMembership.create!(
      committee: @plan_commission,
      member: @plan_member,
      role: "member",
      source: "admin_manual"
    )
  end

  test "a direct committee visit has a directory link above the title even without a roster" do
    [ @council, @plan_commission, @dormant_empty ].each do |committee|
      get committee_path(committee.slug)
      assert_response :success
      assert_select ".committee-article-header nav a[href=?]", committees_path, text: "All committees", count: 1
      link = css_select(".committee-article-header nav a").sole
      assert_select ".committee-article-header nav ~ h1", text: committee.name
      get link["href"]
      assert_response :success
      assert_select ".committees-council-hero"
    end

    reset!
    SiteSetting.instance.update!(access_mode: "gated")
    get committee_path(@plan_commission.slug)
    assert_select ".gate-card"
    assert_select ".committee-article-header nav a[href=?]", committees_path, text: "All committees"
  end

  test "index returns success" do
    get committees_url
    assert_response :success
  end

  test "index shows governance sections" do
    get committees_url
    assert_response :success
    assert_select ".section-label", text: /Advisory Boards/
  end

  test "index shows committee names linking to show pages" do
    get committees_url
    assert_response :success
    assert_select "a[href=?]", committee_path(@council.slug), text: /City Council/
  end

  test "index shows council hero card" do
    get committees_url
    assert_response :success
    assert_select ".committees-council-hero"
    assert_select ".committees-council-name", text: /City Council/
  end

  test "index uses dimensioned responsive committee diagram" do
    get committees_url
    assert_response :success

    assert_select ".committees-diagram[src*=?]", "committee-connections-1200"
    assert_select ".committees-diagram[srcset]"
    assert_select ".committees-diagram[width=?][height=?]", "1200", "600"
    assert_select ".committees-diagram[fetchpriority=?]", "high"
  end

  test "committee diagram links named boxes to their own pages" do
    historical_board = Committee.create!(name: "Central Park West 365 Planning Committee",
      committee_type: "city", status: "dissolved")
    @plan_commission.update!(slug: "local-plan-commission")

    get committees_path
    assert_response :success
    assert_select ".committees-diagram-link[href=?][aria-label=?]", committee_path(@council.slug), @council.name
    assert_select ".committees-diagram-link[href=?][aria-label=?]", committee_path(@plan_commission.slug), @plan_commission.name
    assert_select ".committees-diagram-link[href=?][aria-label=?]", committee_path(historical_board.slug), historical_board.name
    assert_select ".committees-diagram-link[href='/organizations/rotary-club-of-two-rivers'][aria-label='Rotary Club of Two Rivers']"
    assert_select ".committees-diagram-link[aria-label='Board of Appeals']", count: 0
  end

  test "index excludes dissolved committees" do
    dissolved = Committee.create!(
      name: "Dissolved Board", slug: "dissolved-board",
      committee_type: "city", status: "dissolved"
    )
    get committees_url
    assert_response :success
    assert_select "a[href=?]", committee_path(dissolved.slug), count: 0
  end

  test "members index redirects to committees" do
    get "/members"
    assert_response :redirect
    assert_redirected_to committees_path
  end

  test "show returns success" do
    get committee_url(@council.slug)
    assert_response :success
  end

  test "show displays committee name" do
    get committee_url(@council.slug)
    assert_response :success
    assert_select ".committee-article-title", text: /City Council/
  end

  test "a commission introduces its role above the roster and keeps its full description available" do
    @plan_commission.update!(description: "See the [zoning ordinance](https://example.com/zoning).")

    travel_to Date.new(2027, 1, 5) do
      get committee_url(@plan_commission.slug)

      assert_select ".committee-article-header p", text: /recommendations to the City Council/
      assert_select "details.committee-description:not([open])" do
        assert_select "summary", text: "What this group does"
        assert_select "a[href=?]", "https://example.com/zoning", text: "zoning ordinance"
      end
      assert_select "#current-members .committee-roster > p:first-child", text: "Choose a name"
      assert_select "#current-members a[href=?]", member_path(@plan_member, committee: @plan_commission.slug), text: /Bob Jones/
      assert_select "#recent-work h2", "Recent topics"
      assert_select "aside, #spring-election", count: 0
    end
  end

  test "show displays current members sorted by role" do
    vice_chair = Member.create!(name: "Alice Vice")
    CommitteeMembership.create!(
      committee: @council, member: vice_chair,
      role: "vice_chair", source: "admin_manual"
    )
    regular = Member.create!(name: "Charlie Regular")
    CommitteeMembership.create!(
      committee: @council, member: regular,
      source: "admin_manual"
    )

    get committee_url(@council.slug)
    assert_response :success

    # Chair should appear first (Jane Smith), then vice chair (Alice Vice), then regular (Charlie Regular)
    names = css_select(".committee-member-name").map { |n| n.text.strip }
    assert_equal "Jane Smith", names.first
    assert_equal "Alice Vice", names.second
  end

  test "show gives a current city office precedence over a generic member role" do
    MemberPosition.create!(
      member: @plan_member,
      kind: "city_council",
      title: "City Council Member",
      source: "official_website",
      source_url: "https://example.com/council",
      verified_at: Time.current
    )

    get committee_url(@plan_commission.slug)

    assert_select ".committee-member", text: /Bob Jones.*City Council Member/m
  end

  test "show excludes ended memberships" do
    former = Member.create!(name: "Former Member")
    CommitteeMembership.create!(
      committee: @council, member: former,
      source: "admin_manual", ended_on: 1.month.ago
    )

    get committee_url(@council.slug)
    assert_response :success

    names = css_select(".committee-member-name").map { |n| n.text.strip }
    refute_includes names, "Former Member"
  end

  test "show displays recent topic activity" do
    meeting = Meeting.create!(
      body_name: "City Council", meeting_type: "Regular",
      starts_at: 3.days.ago, status: "minutes_posted",
      detail_page_url: "http://example.com/show-test",
      committee: @council
    )
    topic = Topic.create!(
      name: "test topic for show", status: "approved",
      lifecycle_status: "active", last_activity_at: 2.days.ago
    )
    item = AgendaItem.create!(meeting: meeting, title: "Test Item")
    AgendaItemTopic.create!(topic: topic, agenda_item: item)

    get committee_url(@council.slug)
    assert_response :success

    assert_select ".committee-activity a", text: /test topic for show/
  end

  test "show renders description with links" do
    @council.update!(description: "Established under [WI Stats](https://example.com).")
    get committee_url(@council.slug)
    assert_response :success

    assert_select ".committee-description a[href='https://example.com']", text: "WI Stats"
  end
end
