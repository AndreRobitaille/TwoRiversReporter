require "application_system_test_case"
require_relative "../support/council_service_sources"

class MemberServicePeriodJourneysTest < ApplicationSystemTestCase
  include CouncilServiceSources

  test "resident reads Council service dates directly on the full record on a phone" do
    member = Member.create!(name: "Jordan Service Journey")
    source = service_source
    CouncilServicePeriod.record_starts!(period_key: "2024-election", source_version: source, page: 5,
      entries: [ { member_id: member.id, started_on: "2024-04-16" } ])
    page.driver.browser.manage.window.resize_to(320, 844)
    visit member_path(member)
    within(".profile-record-nav") { click_link "Full record" }
    assert_current_path record_member_path(member)
    assert_selector "#council-service-heading", text: "Council service"
    assert_selector ".member-service-period", text: "Term began April 16, 2024"
    assert_no_selector ".member-service-period a"
    assert_operator page.evaluate_script("document.documentElement.scrollWidth"), :<=, 320
    page.save_screenshot(Rails.root.join("tmp/screenshots/member-service-period-mobile.png"))

    page.refresh
    assert_selector ".member-service-period", text: "Term began April 16, 2024"
  end
end
