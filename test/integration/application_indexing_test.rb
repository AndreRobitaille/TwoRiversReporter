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

  test "the admin switch updates public reporting and discovery while application pages keep their indexing policy" do
    set_access_mode("open")
    topic = Topic.create!(name: "Harbor Survey", status: "approved")
    topic.create_topic_briefing!(headline: "A drainage survey will inform repairs on the harbor walk", generation_tier: "full",
      editorial_content: "Staff budgeted for a second drainage survey.")
    admin = User.create!(email_address: "access-mode-http-admin@example.com", status: "active", admin: true)
    sign_in_as_admin(admin)
    visitor = open_session
    etag = assert_reader_mode(visitor, topic, "open")

    %w[gated open].each do |mode|
      patch admin_site_settings_path, params: { site_setting: { access_mode: mode } }
      assert_redirected_to admin_site_settings_path
      assert_equal mode, SiteSetting.access_mode
      etag = assert_reader_mode(visitor, topic, mode, previous_etag: etag)
    end
  end

  test "robots.txt does not disallow applications and drops the verification sentence" do
    get "/robots.txt"

    assert_response :success
    assert_no_match(%r{Disallow:\s*/applications}, response.body)
    assert_not_includes response.body, "Allow discovery; full reporting still requires server-side verification."
    assert_includes response.body, "Allow discovery. The site access mode decides who sees full reporting."
  end

  private

    def assert_reader_mode(visitor, topic, mode, previous_etag: nil)
      gated = mode == "gated"
      visitor.get topic_path(topic), headers: { "If-None-Match" => previous_etag }.compact
      visitor.assert_response :success
      etag = visitor.response.headers["ETag"]
      headline = topic.topic_briefing.headline
      reporting = topic.topic_briefing.editorial_content
      if gated
        assert_includes visitor.response.headers["Cache-Control"], "no-store"
        assert_not_includes visitor.response.body, headline
        assert_not_includes visitor.response.body, reporting
      else
        assert_predicate etag, :present?
        visitor.assert_select "meta[property='og:description'][content=?]", headline
        assert_includes visitor.response.body, reporting
      end
      visitor.assert_select "meta[name='robots'][content*='noindex']", count: 0
      assert_no_match(/noindex/i, visitor.response.headers["X-Robots-Tag"].to_s)

      visitor.get new_public_session_path
      visitor.assert_response :success
      visitor.assert_select ".auth-footnote", text: gated ? "New here? Apply for an account." : "Reading is public."
      visitor.get about_path
      visitor.assert_response :success
      visitor.assert_select "#getting-access a[href=?]", new_application_path, count: gated ? 1 : 0

      visitor.get new_application_path
      visitor.assert_response :success
      assert_equal "noindex, follow", visitor.response.headers["X-Robots-Tag"]

      visitor.get sitemap_path
      visitor.assert_response :success
      assert_includes visitor.response.headers["Cache-Control"], "no-store"
      urls = Nokogiri::XML(visitor.response.body).xpath("//*[local-name()='loc']").map(&:text)
      if gated
        assert_equal [ root_url, about_url ], urls
      else
        assert_includes urls, topic_url(topic)
      end
      assert urls.none? { |url| URI.parse(url).path.start_with?("/applications") }

      etag
    end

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
