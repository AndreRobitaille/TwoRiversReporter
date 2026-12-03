require "application_system_test_case"
require_relative "../support/council_attendance_setup"

class MemberCouncilAttendanceJourneysTest < ApplicationSystemTestCase
  include CouncilAttendanceSetup

  test "resident sees the attendance totals change after a roll call is corrected on a phone" do
    setup_council_attendance
    council_meeting("2024-04-16", attendance: "present")
    missing = council_meeting("2024-04-17")
    page.driver.browser.manage.window.resize_to(390, 844)
    visit member_path(@member)
    within "#council-attendance" do
      assert_selector "[data-attendance-status='present'] dd", text: "1", exact_text: true
      assert_selector "[data-attendance-status='unknown'] dd", text: "1", exact_text: true
      assert_text "Apr 16, 2024 – Apr 17, 2024"
    end
    visit record_member_path(@member, anchor: "attendance")
    within ".record-council-attendance" do
      assert_selector "[data-status='present']", exact_text: "1 present"
      assert_selector "[data-status='unknown']", exact_text: "1 not recorded"
    end
    missing.meeting_attendances.create!(member: @member, status: "excused", attendee_type: "voting_member")
    page.refresh
    within ".record-council-attendance" do
      assert_selector "[data-status='excused']", exact_text: "1 excused"
      assert_no_selector "[data-status='unknown']"
    end
    visit member_path(@member)
    assert_selector "#council-attendance [data-attendance-status='excused'] dd", text: "1", exact_text: true
    assert_selector "#council-attendance [data-attendance-status='unknown'] dd", text: "0", exact_text: true
    assert_operator page.evaluate_script("document.documentElement.scrollWidth"), :<=, 390
  end
end
