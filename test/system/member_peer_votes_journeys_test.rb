require "application_system_test_case"
require_relative "../support/peer_votes_setup"

class MemberPeerVotesJourneysTest < ApplicationSystemTestCase
  include PeerVotesSetup

  test "desktop shows the majority and peer panels together and opens the actual decision" do
    setup_peer_votes
    4.times do |index|
      @split.votes.create!(member: Member.create!(name: "Council colleague #{index}"), value: "no")
    end
    page.driver.browser.manage.window.resize_to(1366, 950)
    visit record_member_path(@member, section: "comparisons")
    assert_selector ".vote-stat", text: /0\s+of 1/
    assert_equal find(".vote-overview").native.rect.y, find(".vote-peers").native.rect.y
    assert_no_link "See what the Council decided"
    assert_no_link "Include other years and committees"
    within "#split-issues" do
      find("summary", text: "Who voted which way?").click
      assert_text @peer.name
      click_link "Meeting and sources", match: :first
    end
    assert_current_path meeting_path(@comparison_meeting)
  end

  test "reader opens a comparison pages its decisions and inspects divided votes and exclusions on a phone" do
    setup_peer_votes
    26.times { |n| comparison_motion("Additional policy decision #{n}") }
    page.driver.browser.manage.window.resize_to(390, 844)
    visit member_path(@member)
    within(".profile-record-nav") { click_link "Compare votes" }
    assert_selector ".profile-record-nav [aria-current=page]", text: "Compare votes"
    assert_selector "#split-heading", text: "When the Council split"
    within "#peer-comparisons" do
      click_link "1 differed"
    end
    assert_selector "[data-comparison-motion]", count: 1
    assert_selector ".member-comparison-result", text: "Voted differently on 1 of 1 divided decisions."
    click_link "Back to #{@member.name}'s record"
    within "#peer-comparisons" do
      find("summary", text: "Include unanimous decisions").click
      find("a", text: /97% same.*28 of 29 votes/m).click
    end
    assert_selector ".member-comparison-result", text: "Same vote on 28 of 29 decisions."
    assert_selector "[data-comparison-motion]", count: 25
    within(".member-vote-pages") { click_link "2", exact: true }
    assert_selector "[data-comparison-motion]", count: 4
    assert_selector "[data-comparison-motion='#{@agree.id}']", text: @agree.description
    click_link "Divided votes"
    assert_selector "[data-comparison-motion]", count: 1
    assert_selector ".member-comparison-result", text: "Same vote on 0 of 1 decisions."
    assert_selector ".member-vote-views [aria-current=page]", text: "Divided votes"
    click_link @split.description
    assert_current_path meeting_path(@comparison_meeting)
    page.go_back
    assert_selector "[data-comparison-motion='#{@split.id}']"
    assert_no_text "Vote inferred from attendance"
    find(".member-comparison-method summary").click
    assert_text "Vote inferred from attendance"
    assert_text "Jordan Attendance: Recused"
    assert_operator page.evaluate_script("document.documentElement.scrollWidth"), :<=, 390
    click_link "Back to #{@member.name}'s record"
    assert_selector ".record-scope", text: /Council term.*Apr 16, 2024/
    assert_equal "2024-election", URI.decode_www_form(URI.parse(page.current_url).query).to_h.fetch("term")
    assert_selector "#peer-comparisons"
  end
end
