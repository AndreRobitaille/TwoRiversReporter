require "application_system_test_case"
require_relative "../support/council_period_setup"

class MemberCouncilPeriodJourneysTest < ApplicationSystemTestCase
  include CouncilPeriodSetup

  test "resident selects an older period and keeps it through views pages and a meeting visit" do
    setup_council_periods
    page.driver.browser.manage.window.resize_to(390, 844)
    visit member_path(@member)
    assert_selector ".member-vote-motion", text: "Current road project 25"
    select "Apr 20, 2021 – Apr 15, 2024", from: "Council record"
    click_button "Show record"
    assert_selector "#council-attendance [data-attendance-status=absent] dd", text: "1", exact_text: true
    assert_selector ".member-vote-motion", text: "Earlier road project 25"
    assert_no_text "Current road project"
    click_link "All recorded votes"
    assert_selector ".member-recorded-motion", count: 25
    assert_field "Council record", with: "2021-election"
    within(".member-vote-pages") { click_link "2", exact: true }
    assert_selector ".member-recorded-motion", count: 1, text: "Earlier road project 0"
    click_link "Meeting and sources"
    assert_current_path meeting_path(@old_meeting)
    page.go_back
    assert_selector ".member-recorded-motion", text: "Earlier road project 0"
    click_link "Featured votes"
    wait_for_turbo_navigation
    assert_field "Council record", with: "2021-election"
    assert_selector ".member-vote-motion", text: "Earlier road project 25"
    select "All available records", from: "Council record"
    click_button "Show record"
    wait_for_turbo_navigation
    assert_field "Council record", with: "all"
    assert_selector ".member-vote-motion", text: "Current road project 25"
    assert_operator page.evaluate_script("document.documentElement.scrollWidth"), :<=, 390
  end

  test "phone reader returns from the vote archive to work and attendance summaries" do
    setup_council_periods
    page.driver.browser.manage.window.resize_to(390, 844)
    visit member_path(@member)
    within(".profile-record-nav") { click_link "Full record" }
    assert_current_path record_member_path(@member)
    wait_for_turbo_navigation
    assert_selector ".member-full-record #voting-record"
    assert_selector "#record-work-heading", text: "Work and decisions"
    assert_equal "rgb(255, 255, 255)", page.evaluate_script("getComputedStyle(document.querySelector('.record-main')).backgroundColor")
    assert_equal "rgb(255, 255, 255)", page.evaluate_script("getComputedStyle(document.querySelector('.record-topic-list h3')).color")
    assert_not_equal "rgba(0, 0, 0, 0)", page.evaluate_script("getComputedStyle(document.querySelector('.record-topic-list h3')).backgroundColor")
    assert_not_equal "rgba(0, 0, 0, 0)", page.evaluate_script("getComputedStyle(document.querySelector('.record-service-panel')).backgroundColor")
    assert_selector "#attendance", text: "1 present"
    assert_no_text "Check attendance on a date"
    assert_no_field "Council term"
    fill_in "Find a vote", with: "Current road project 25"
    click_button "Search", exact: true
    assert_selector ".member-recorded-motion", text: "Current road project 25", count: 1
    assert_selector "#attendance", text: "1 present"
    assert_no_selector ".member-vote-filter-options"
    click_link "Meeting and sources", exact: true
    assert_current_path meeting_path(@current_meeting)
    wait_for_turbo_navigation
    assert_selector "h1", text: /City Council/i
    page.go_back
    assert_current_path record_member_path(@member), ignore_query: true
    wait_for_turbo_navigation
    assert_field "Find a vote", with: "Current road project 25"
    within("#voting-record") { click_link "Back to full record" }
    assert_current_path record_member_path(@member)
    wait_for_turbo_navigation
    assert_selector "#record-work-heading", text: "Work and decisions"
    assert_selector "#attendance", text: "1 present"
    within(".profile-record-nav") { click_link "Promises" }
    assert_current_path member_path(@member)
    assert_operator page.evaluate_script("document.documentElement.scrollWidth"), :<=, 390
  end
end
