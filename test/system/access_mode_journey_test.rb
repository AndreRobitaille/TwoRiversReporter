require "application_system_test_case"

class AccessModeJourneyTest < ApplicationSystemTestCase
  test "the admin access switch applies in both directions to a reader returning through browser history" do
    admin = User.create!(email_address: "access-mode-admin@example.com", status: "active", admin: true)
    admin.passkey_credentials.create!(external_id: "access-mode-passkey", public_key: "fixture", sign_count: 0)
    topic = Topic.create!(name: "Harbor Walk Repairs", status: "approved")
    reporting = "The revised cost estimate includes a new drainage survey."
    topic.create_topic_briefing!(headline: "Council reviewed the harbor walk timetable", generation_tier: "full",
      editorial_content: reporting, generation_data: { "editorial_analysis" => { "current_state" => reporting } })

    using_session(:access_admin) { sign_in_by_email(admin) }

    visit topic_path(topic)
    assert_text reporting
    assert_no_link "Apply", href: new_application_path
    leave_for_topics_index

    save_mode("gated")

    page.go_back
    assert_current_path topic_path(topic)
    assert_text(/Sign in to keep reading/i)
    assert_no_text reporting
    within(".site-nav") { assert_link "Apply", href: new_application_path }

    page.go_forward
    assert_current_path topics_path
    within(".site-nav") { assert_link "Apply", href: new_application_path }

    save_mode("open")

    page.go_back
    assert_current_path topic_path(topic)
    assert_text reporting
    assert_no_text(/Sign in to keep reading/i)
    assert_no_link "Apply", href: new_application_path
  end

  private

    def leave_for_topics_index
      within(".site-nav") { click_link "Topics" }
      assert_current_path topics_path
      wait_for_turbo_navigation
    end

    def save_mode(mode)
      using_session(:access_admin) do
        visit admin_root_path
        within(".adm-sidebar") { click_link "Access Mode" }
        assert_current_path admin_site_settings_path
        choose "site_setting_access_mode_#{mode}"
        click_button "Save access mode"
        assert_text "Access mode is now #{mode}."
        assert_checked_field "site_setting_access_mode_#{mode}"
        assert_equal mode, SiteSetting.access_mode
      end
    end
end
