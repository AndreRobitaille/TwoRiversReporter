require "test_helper"

class ApplicationIndexingTest < ActionDispatch::IntegrationTest
  test "application pages send X-Robots-Tag noindex follow" do
    get new_application_path
    assert_response :success
    assert_robots_noindex_follow

    get submitted_applications_path
    assert_response :success
    assert_robots_noindex_follow

    _user, application, link = pending_applicant("index-edit@example.com")
    get edit_application_path(application, token: link.raw_token)
    assert_response :success
    assert_robots_noindex_follow
  end

  test "a validation error on update re-renders with X-Robots-Tag noindex follow" do
    _user, application, link = pending_applicant("index-invalid-name@example.com")

    patch application_path(application), params: {
      token: link.raw_token,
      membership_application: {
        last_name: "Member",
        street: "123 Main St",
        city: "Two Rivers",
        state: "WI"
      }
    }

    assert_response :unprocessable_entity
    assert_robots_noindex_follow
  end

  test "an invalid application token redirects to the new page with X-Robots-Tag noindex follow" do
    _user, application, _link = pending_applicant("index-bad-token@example.com")

    get edit_application_path(application, token: "not-a-token")
    assert_redirected_to new_application_path
    assert_robots_noindex_follow

    get edit_application_path(id: 0, token: "not-a-token")
    assert_redirected_to new_application_path
    assert_robots_noindex_follow

    patch application_path(application), params: {
      token: "not-a-token",
      membership_application: {
        first_name: "Jane",
        last_name: "Member",
        street: "123 Main St",
        city: "Two Rivers",
        state: "WI"
      }
    }
    assert_redirected_to new_application_path
    assert_robots_noindex_follow
  end

  test "an expired application token redirects to the new page with X-Robots-Tag noindex follow" do
    user = User.create!(email_address: "index-expired@example.com", status: "pending", disabled_at: Time.current)
    application = user.membership_applications.create!(status: "email_pending")
    link = MagicLink.create_for!(user, purpose: "application", expires_at: 1.minute.ago)

    get edit_application_path(application, token: link.raw_token)
    assert_redirected_to new_application_path
    assert_robots_noindex_follow

    patch application_path(application), params: {
      token: link.raw_token,
      membership_application: {
        first_name: "Jane",
        last_name: "Member",
        street: "123 Main St",
        city: "Two Rivers",
        state: "WI"
      }
    }
    assert_redirected_to new_application_path
    assert_robots_noindex_follow
  end

  test "starting an application redirects with X-Robots-Tag noindex follow" do
    post applications_path, params: { email_address: "" }

    assert_redirected_to new_application_path
    assert_robots_noindex_follow
  end

  test "a rate limited application start still sends X-Robots-Tag noindex follow" do
    original_cache = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new

    10.times do
      post applications_path, params: { email_address: "rate-limited@example.com" }
      assert_redirected_to new_application_path
      assert_robots_noindex_follow
    end

    post applications_path, params: { email_address: "rate-limited@example.com" }
    assert_redirected_to new_application_path
    assert_equal "Try again later.", flash[:alert]
    assert_robots_noindex_follow
  ensure
    Rails.cache = original_cache
  end

  test "open mode hides application invitations and still serves the form" do
    [
      -> { SiteSetting.delete_all },
      -> {
        SiteSetting.delete_all
        SiteSetting.create!(access_mode: "open", singleton_guard: 0)
      }
    ].each do |prepare|
      prepare.call

      get root_path
      assert_response :success
      assert_select "nav.site-nav a", text: "Apply", count: 0

      get new_public_session_path
      assert_response :success
      assert_select "a", text: "Apply for an account", count: 0
      assert_match(%r{<p class="auth-footnote">\s*Reading is public\.\s*</p>}, response.body)

      get new_application_path
      assert_response :success
    end
  end

  test "gated mode keeps application invitations" do
    set_access_mode("gated")

    get root_path
    assert_response :success
    assert_select "nav.site-nav a", text: "Apply"

    get new_public_session_path
    assert_response :success
    assert_select "a[href=?]", new_application_path, text: "Apply for an account"
    assert_match(/New here\?\s*<a[^>]*>Apply for an account<\/a>\./, response.body)
    assert_not_includes response.body, "Reading is public."
  end

  test "sign in succeeds without X-Robots-Tag noindex in either access mode" do
    %w[open gated].each do |mode|
      set_access_mode(mode)

      get new_public_session_path
      assert_response :success
      assert_no_robots_noindex
    end
  end

  test "signed-in account tools keep working and stay indexable in either access mode" do
    user = User.create!(email_address: "index-settings@example.com", status: "active")
    sign_in_as(user)

    %w[open gated].each do |mode|
      set_access_mode(mode)

      get settings_profile_path
      assert_response :success
      assert_includes response.body, "Your account is active"
      assert_not_includes response.body, "Start an application"
      assert_no_robots_noindex

      get settings_security_path
      assert_response :success
      assert_includes response.body, "Passkeys"
      assert_no_robots_noindex

      get settings_api_keys_path
      assert_response :success
      assert_includes response.body, "Your API keys"
      assert_no_robots_noindex
    end
  end

  test "reporting pages do not send X-Robots-Tag noindex in either access mode" do
    topic = Topic.create!(name: "Harbor Walk Repair", status: "approved")
    meeting = Meeting.create!(
      body_name: "City Council Meeting",
      starts_at: 2.days.ago,
      detail_page_url: "https://example.com/harbor-walk-meeting"
    )

    %w[open gated].each do |mode|
      set_access_mode(mode)

      [ root_path, topic_path(topic), meeting_path(meeting) ].each do |path|
        get path
        assert_response :success, "#{path} in #{mode}"
        assert_no_robots_noindex
      end
    end
  end

  test "sitemap xml does not list application urls in open or anonymous gated mode" do
    set_access_mode("open")
    get sitemap_path
    assert_response :success
    assert_not_includes response.body, "/applications"

    set_access_mode("gated")
    get sitemap_path
    assert_response :success
    assert_not_includes response.body, "/applications"
  end

  test "robots.txt does not disallow applications and drops the verification sentence" do
    get "/robots.txt"

    assert_response :success
    assert_no_match(%r{Disallow:\s*/applications}, response.body)
    assert_not_includes response.body, "Allow discovery; full reporting still requires server-side verification."
    assert_includes response.body, "Allow discovery. The site access mode decides who sees full reporting."
  end

  private

    def pending_applicant(email)
      user = User.create!(email_address: email, status: "pending", disabled_at: Time.current)
      application = user.membership_applications.create!(status: "email_pending")
      link = MagicLink.create_for!(user, purpose: "application")
      [ user, application, link ]
    end

    def set_access_mode(mode)
      SiteSetting.delete_all
      SiteSetting.create!(access_mode: mode, singleton_guard: 0)
    end

    def assert_robots_noindex_follow
      assert_equal "noindex, follow", response.headers["X-Robots-Tag"]
    end

    def assert_no_robots_noindex
      assert_no_match(/noindex/i, response.headers["X-Robots-Tag"].to_s)
    end
end
