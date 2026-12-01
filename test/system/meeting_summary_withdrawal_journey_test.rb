require "application_system_test_case"
require_relative "../support/meeting_summary_withdrawal_scenario"

class MeetingSummaryWithdrawalJourneyTest < ApplicationSystemTestCase
  include MeetingSummaryWithdrawalScenario
  include ActiveJob::TestHelper

  setup do
    @previous_setting = SiteSetting.first
    @previous_mode = @previous_setting&.access_mode
    SiteSetting.instance.update!(access_mode: "open")
  end

  teardown do
    clean_summary_withdrawal_scenario
    @previous_setting ? @previous_setting.update!(access_mode: @previous_mode) : SiteSetting.first&.destroy!
  end

  test "resident follows official evidence after saved meeting analysis is withdrawn" do
    build_summary_withdrawal_scenario
    visit meeting_path(@meeting)
    assert_text CLAIM
    assert_text SECOND_CLAIM
    assert_selector "a[href='#{@document.source_url}']"
    without_summary_providers do
      download_summary_source("Synthetic revised source")
      visit meeting_path(@meeting)
      assert_text "Generated analysis was withdrawn because its supporting evidence changed."
      assert_no_text CLAIM
      assert_no_text SECOND_CLAIM
      assert_selector "a[href='#{@document.source_url}']"
      click_link "Back to Meetings"
      assert_current_path meetings_path
      visit meeting_path(@meeting)
      assert_text "Generated analysis was withdrawn because its supporting evidence changed."
      assert_selector "a[href='#{@document.source_url}']"
      assert_no_text CLAIM
    end
  end

  test "resident reads official agenda items during recovery and sees the rebuilt preview on return" do
    build_summary_withdrawal_scenario
    briefing = @topic.create_topic_briefing!(headline: "Synthetic old library briefing",
      editorial_content: "Synthetic context for the planned renovation", generation_tier: "full")
    summary_providers { SummarizeMeetingJob.perform_now(@meeting.id, mode: :agenda_preview) }
    clear_enqueued_jobs

    visit meeting_path(@meeting)
    assert_text CLAIM

    without_summary_providers { briefing.update!(headline: "Synthetic current library briefing") }
    visit meeting_path(@meeting)
    assert_selector "h2", text: /official agenda/i
    assert_selector "section.meeting-official-agenda li", text: @items.first.title
    assert_selector "section.meeting-official-agenda li", text: @items.last.title
    assert_selector "a[href='#{@document.source_url}']", text: /agenda/i
    assert_no_text CLAIM

    repaired_headline = "Synthetic rebuilt preview from current context"
    @response_data[:headline] = repaired_headline
    summary_providers { perform_enqueued_jobs(only: SummarizeMeetingJob) }
    visit meeting_path(@meeting)
    assert_text repaired_headline
    assert_no_selector "section.meeting-official-agenda"
  end
end
