require "application_system_test_case"

class ResidentNavigationJourneysTest < ApplicationSystemTestCase
  setup do
    page.driver.browser.manage.window.resize_to(1280, 900)
    @topic = Topic.create!(name: "browser water improvement", status: "approved",
      lifecycle_status: "active", resident_impact_score: 5, last_activity_at: 1.day.ago)
    @meeting = Meeting.create!(body_name: "City Council Meeting", starts_at: 5.days.from_now,
      detail_page_url: "https://example.com/browser-council")
    item = @meeting.agenda_items.create!(title: "Water improvement proposal")
    AgendaItemTopic.create!(agenda_item: item, topic: @topic)
  end

  test "mobile search follows the matched agenda record and a separate legacy vote to the correct member" do
    @meeting.update!(starts_at: 2.days.ago)
    @meeting.agenda_items.first.update!(title: "26-191 Water improvement proposal")
    section = @meeting.agenda_items.create!(title: "New business", kind: "section")
    member = Member.create!(name: "Jesse Waterfront")
    motion = @meeting.motions.create!(agenda_item: section, description: "Support a drainage grant application", outcome: "passed")
    motion.votes.create!(member: member, value: "no")
    @meeting.meeting_summaries.create!(summary_type: "minutes_recap", generation_data: {
      "headline" => "Drainage work considered", "item_details" => [ { "agenda_item_title" => "Second grant" } ]
    })
    page.driver.browser.manage.window.resize_to(390, 844)
    visit root_path
    find("a[aria-label='Search topics and meetings']").click
    fill_in "q", with: "26-191"
    click_button "Search", exact: true
    assert_text "See meeting records below."
    assert_no_selector ".topics-card"
    within ".search-meeting-result" do
      assert_text "26-191 Water improvement proposal"
      assert_selector "a[href='#{topic_path(@topic)}']"
      assert_operator page.evaluate_script("document.documentElement.scrollWidth"), :<=, 390
      find("a[href='#{meeting_path(@meeting)}']").click
    end
    assert_current_path meeting_path(@meeting)
    within ".meeting-recorded-votes" do
      assert_text motion.description
      assert_selector ".meeting-vote-row--no", text: member.name
      click_link member.name
    end
    assert_current_path member_path(member)
    assert_selector "h1", text: /Jesse Waterfront/i
    page.go_back
    assert_current_path meeting_path(@meeting)
    page.go_back
    assert_selector ".search-meeting-result"
    click_link "Clear"
    assert_current_path topics_path
    assert_field "q", with: ""
    assert_no_selector ".search-meeting-result"
  end

  test "anonymous resident follows homepage topic and meeting links in open mode" do
    assert_resident_navigation
  end

  test "the meetings list skips unused scripts and Share works on a Turbo visit" do
    visit meetings_path
    assert_selector ".meetings-card[href='#{meeting_path(@meeting)}']"
    assert_empty loaded_controller_scripts
    document_time = page.evaluate_script("performance.timeOrigin")

    find(".meetings-card[href='#{meeting_path(@meeting)}']").click
    assert_current_path meeting_path(@meeting)
    wait_for_turbo_navigation
    assert_equal document_time, page.evaluate_script("performance.timeOrigin")
    click_button "Share", exact: true
    assert_button "Copy summary"
    assert_includes loaded_controller_scripts, "controllers/share_controller"
    send_keys :escape
    assert_no_button "Copy summary"
  end

  test "desktop readers open a committee directly from the diagram while phones can still zoom" do
    council = Committee.find_or_create_by!(name: "City Council")
    plan_commission = Committee.find_or_create_by!(name: "Plan Commission")

    visit committees_path
    within ".committees-diagram-content" do
      assert_no_selector ".committees-diagram-zoom"
      find_link(plan_commission.name).click
    end
    assert_current_path committee_path(plan_commission.slug)
    assert_selector "h1", text: /Plan Commission/i

    visit committees_path
    find(".committees-diagram-link", match: :first).send_keys(:enter)
    assert_current_path committee_path(council.slug)
    assert_selector "h1", text: /City Council/i

    page.driver.browser.manage.window.resize_to(390, 844)
    visit committees_path
    within ".committees-diagram-content" do
      assert_no_link council.name
      zoom = find("button[aria-label='Zoom committee diagram'][aria-expanded='false']")
      zoom.click
      assert_selector ".committees-diagram-zoom[aria-expanded='true']"
      zoom.click
      assert_selector ".committees-diagram-zoom[aria-expanded='false']"
    end
    find(".committees-card[href='#{committee_path(plan_commission.slug)}']").click
    assert_current_path committee_path(plan_commission.slug)
    assert_selector "h1", text: /Plan Commission/i
  end

  test "readers can reach a service club profile from the chart and phone directory" do
    visit committees_path
    within ".committees-diagram-content" do
      find_link("Two Rivers Optimist Club").click
    end
    assert_current_path "/organizations/two-rivers-optimist-club"
    assert_selector "h1", text: /Two Rivers Optimist Club/i
    assert_text "local scholarships"
    assert_selector "a[href*='optimist.org/'][target='_blank']", text: /Club listing.*opens in a new tab/i

    page.driver.browser.manage.window.resize_to(390, 844)
    click_link "All committees"
    assert_current_path committees_path
    within "#community-organizations" do
      find_link(href: "/organizations/kiwanis-club-of-two-rivers").click
    end
    assert_current_path "/organizations/kiwanis-club-of-two-rivers"
    assert_selector "h1", text: /Kiwanis Club of Two Rivers/i
    assert_text "gave up its Kiwanis International charter"
  end

  test "the mobile Council roster starts with a closed election guide and election links open it" do
    travel_to Date.new(2027, 2, 1) do
      council = Committee.find_or_create_by!(name: "City Council")
      member = Member.create!(name: "Mark Bittner")
      CommitteeMembership.create!(committee: council, member: member, role: "member", source: "admin_manual")
      profile = member_path(member)

      page.driver.browser.manage.window.resize_to(390, 844)
      visit committee_path(council.slug)
      assert_selector "#current-members a[href='#{profile}']"
      assert_selector "#spring-election details:not([open]) > summary", text: "Spring 2027 Council election"
      assert_selector "#spring-election summary", text: "Election Day · April 6"
      assert_selector "#spring-election summary", text: "Show election details"
      assert_operator find("#spring-election").native.rect.y, :<, find("#current-members").native.rect.y
      assert_no_selector "#spring-election .election-timeline"
      find("#spring-election summary", text: "Show election details").send_keys(:enter)
      assert_selector "#spring-election a[href='#{profile}']", text: member.name
      find("#spring-election summary", text: "Hide election details").click
      assert_selector "#spring-election summary", text: "Show election details"
      assert_no_selector "#spring-election .election-timeline"

      visit root_path
      click_link "Spring 2027 City Council election"
      assert_selector "#spring-election a[href='#{profile}']"
      find("#spring-election a[href='#{profile}']").click
      within ".council-work" do
        assert_field "Find a vote or meeting"
        find("summary").send_keys(:enter)
        assert_no_field "Find a vote or meeting"
        find("summary").send_keys(:enter)
        assert_field "Find a vote or meeting"
      end
      click_link "Election dates"
      assert_selector "#spring-election a[href='#{profile}']"

      page.driver.browser.manage.window.resize_to(1280, 900)
      visit committee_path(council.slug)
      assert_selector "#spring-election h2", text: "Spring 2027 Council election"
      assert_selector "#spring-election .council-election-date", text: "Election Day · April 6"
      assert_selector "#spring-election a[href='#{profile}']"
      assert_no_selector "#spring-election summary"
    end
  end

  test "anonymous resident follows homepage topic and meeting links in gated mode" do
    SiteSetting.create!(access_mode: "gated", singleton_guard: 0)
    assert_resident_navigation
  end

  test "approved member follows homepage topic and meeting links in gated mode" do
    SiteSetting.create!(access_mode: "gated", singleton_guard: 0)
    sign_in_by_email(User.create!(email_address: "navigation-member@example.com", status: "active"))
    assert_resident_navigation
  end

  test "member follows a communications topic without an agenda detail card" do
    SiteSetting.create!(access_mode: "gated", singleton_guard: 0)
    @topic.update!(name: "city administrator conduct and council oversight")
    MeetingSummary.create!(meeting: @meeting, summary_type: "agenda_preview", generation_data: {
      "headline" => "Council will hear resident concerns",
      "public_input" => [], "item_details" => []
    })
    sign_in_by_email(User.create!(email_address: "communications-reader@example.com", status: "active"))

    visit meeting_path(@meeting)
    page.driver.browser.manage.window.resize_to(390, 844)
    assert_selector ".meeting-related-topics a[href='#{topic_path(@topic)}']", count: 1
    assert_operator page.evaluate_script("document.documentElement.scrollWidth"), :<=, 390
    page.execute_script("document.querySelector('.meeting-related-topics').scrollIntoView({block: 'center'})")
    page.save_screenshot(Rails.root.join("tmp/screenshots/meeting-topic-fallback-mobile.png"))
    find(".meeting-related-topics a[href='#{topic_path(@topic)}']").click
    assert_current_path topic_path(@topic)
    assert_selector "h1", text: /#{Regexp.escape(@topic.name)}/i
    page.go_back
    assert_current_path meeting_path(@meeting)
    page.refresh
    assert_selector ".meeting-related-topics a[href='#{topic_path(@topic)}']", count: 1
    page.driver.browser.manage.window.resize_to(1280, 900)
    page.save_screenshot(Rails.root.join("tmp/screenshots/meeting-topic-fallback-desktop.png"))
  end

  test "member follows a voter profile from a meeting and topic and returns to the record" do
    SiteSetting.create!(access_mode: "gated", singleton_guard: 0)
    @meeting.update!(starts_at: 1.day.ago)
    item = @meeting.agenda_items.first
    member = Member.create!(name: "Jordan Navigation")
    motion = @meeting.motions.create!(agenda_item: item, description: "Approve water improvements", outcome: "passed")
    motion.votes.create!(member: member, value: "yes")
    @meeting.meeting_summaries.create!(summary_type: "minutes_recap", generation_data: {
      "headline" => "Water improvements approved", "item_details" => [
        { "agenda_item_id" => item.id, "agenda_item_title" => item.title, "summary" => "Approved the improvements." }
      ]
    })
    sign_in_by_email(User.create!(email_address: "voter-navigation@example.com", status: "active"))

    visit meeting_path(@meeting)
    page.driver.browser.manage.window.resize_to(390, 844)
    assert_selector ".meeting-vote-breakdown[open] .meeting-vote-member", text: member.name
    find(".meeting-vote-breakdown summary").click
    assert_no_selector ".meeting-vote-member"
    find(".meeting-vote-breakdown summary").click
    within ".meeting-vote-list" do
      click_link member.name
    end
    assert_current_path member_path(member)
    assert_selector "h1", text: /Jordan Navigation/i
    find(".member-topic-name a[href='#{topic_path(@topic)}']").click
    assert_current_path topic_path(@topic)
    within ".votes-grid" do
      click_link member.name
    end
    assert_current_path member_path(member)
    find(".member-topic-votes a[href='#{meeting_path(@meeting)}']").click
    assert_current_path meeting_path(@meeting)
    page.refresh
    assert_selector ".meeting-vote-list a[href='#{member_path(member)}']", text: member.name
    assert_operator page.evaluate_script("document.documentElement.scrollWidth"), :<=, 390
    page.execute_script("document.querySelector('.meeting-vote-breakdown').scrollIntoView({block: 'center'})")
    page.save_screenshot(Rails.root.join("tmp/screenshots/voter-profile-link-mobile.png"))
  end

  private

    def loaded_controller_scripts
      page.evaluate_script(<<~JS)
        (() => {
          const imports = JSON.parse(document.querySelector('script[type="importmap"]').textContent).imports
          const resources = new Set(performance.getEntriesByType("resource").map(entry => entry.name))
          return Object.keys(imports).filter(name =>
            name.endsWith("_controller") && resources.has(new URL(imports[name], document.baseURI).href))
        })()
      JS
    end

    def assert_resident_navigation
      visit root_path
      find("a.top-story[href='#{topic_path(@topic)}']").click
      assert_current_path topic_path(@topic)
      assert_selector "h1", text: /#{Regexp.escape(@topic.name)}/i

      visit root_path
      find("a.nextup-card[href='#{meeting_path(@meeting)}']").click
      assert_current_path meeting_path(@meeting)
      assert_selector "h1", text: /Council/i

      within ".site-nav" do
        click_link "Topics", exact: true
      end
      assert_current_path topics_path
      assert_selector "a[href='#{topic_path(@topic)}']", text: /#{Regexp.escape(@topic.name)}/i

      within ".site-nav" do
        click_link "Meetings", exact: true
      end
      assert_current_path meetings_path
      assert_selector "a[href='#{meeting_path(@meeting)}']"
    end
end
