require "application_system_test_case"
require "net/http"

class ApiKeyJourneysTest < ApplicationSystemTestCase
  # A failed browser check can leave the one-time reveal on screen. Nothing
  # from this journey should become a screenshot or HTML artifact in CI.
  def take_failed_screenshot
  end

  test "owner copies a new key reads a topic then revokes only that bearer" do
    owner = User.create!(email_address: "issuing-owner@example.test", status: "active")
    other = User.create!(email_address: "unrelated-owner@example.test", status: "active")
    unrelated, other_secret = ApiAccessToken.issue!(user: other, name: "Another account", expires_in: 90.days)
    topic = Topic.create!(name: "Synthetic marina pier repairs", status: "approved")
    assert ActionController::Base.allow_forgery_protection
    sign_in_by_email(owner)
    anchor = owner.sessions.sole
    assert_predicate anchor, :recently_reauthenticated?
    context = SessionContext.new(ip_prefix: NetworkPrefix.for(anchor.ip_address),
      device_fingerprint: DeviceFingerprint.for(page.evaluate_script("navigator.userAgent")))
    assert context.matches?(anchor)

    visit root_path
    within(".site-nav") { click_link "Account" }
    within(".tab-bar") { click_link "API keys" }
    assert_current_path settings_api_keys_path
    assert_no_text unrelated.name
    click_link "Create API key"
    fill_in "Name", with: "Pier notebook"
    select "30 days", from: "Expires after"
    click_button "Create API key"
    assert_selector ".api-key-reveal-title", text: "Pier notebook"
    key = owner.api_access_tokens.sole
    assert_equal [ owner.id, "Pier notebook" ], [ key.user_id, key.name ]
    assert_in_delta 30.days.from_now, key.expires_at, 1.minute
    assert_nil key.last_used_at
    assert_nil key.revoked_at
    secret = copy_revealed_key
    assert secret.start_with?("trr_#{key.public_id}_"), "Copied key has a different public ID"
    assert ApiAccessToken.digest(secret.split("_").last) == key.secret_digest, "Copied key does not match the stored digest"
    assert_key_audit(owner, key, "api_key.create", secret)
    assert_topic_read(topic, secret)
    assert_not_nil key.reload.last_used_at

    click_link "Done — back to API keys"
    assert_current_path settings_api_keys_path
    page.refresh
    assert_metadata_only(key, secret)
    assert_no_text unrelated.name
    accept_confirm(/Revoke Pier notebook\?/) { click_button "Revoke key", exact: true }
    assert_selector "[role=status]", text: "API key revoked."
    assert_not_nil key.reload.revoked_at
    assert_key_audit(owner, key, "api_key.revoke", secret)
    assert_equal "401", read_topic(topic, secret).code
    assert_nil unrelated.reload.revoked_at
    assert_topic_read(topic, other_secret)
    page.refresh
    assert_metadata_only(key, secret)
    assert_selector ".api-key-entry .badge", text: /revoked/i
    assert_no_button "Revoke key"
  end

  private

    def copy_revealed_key
      browser = page.driver.browser
      browser.execute_cdp("Browser.grantPermissions", origin: page.evaluate_script("location.origin"),
        permissions: %w[clipboardReadWrite clipboardSanitizedWrite])
      begin
        revealed = find("#api-key-secret[readonly]").value
        assert !revealed.empty? && !page.current_url.include?(revealed), "Missing or misplaced one-time secret"
        click_button "Copy API key"
        assert_selector ".api-key-reveal [role=status]", text: /Copied/
        copied = page.evaluate_async_script(<<~JS)
          const done = arguments[0]
          navigator.clipboard.readText().then(done, () => done(null))
        JS
        assert copied == revealed, "Browser clipboard does not contain the revealed key"
        copied
      ensure
        begin
          assert page.evaluate_async_script(<<~JS), "Could not clear the test clipboard"
            const done = arguments[0]
            navigator.clipboard.writeText("").then(() => done(true), () => done(false))
          JS
        ensure
          browser.execute_cdp("Browser.resetPermissions")
        end
      end
    end

    def assert_metadata_only(key, secret)
      assert_selector ".api-key-entry h3", text: key.name
      assert_selector ".api-key-entry code", text: "…#{key.display_hint}"
      assert_no_selector "#api-key-secret", visible: :all
      refute page.html.include?(secret) || page.html.include?(key.secret_digest), "Credential exposed in settings"
    end

    def assert_key_audit(owner, key, action, secret)
      event = AuditEvent.where(subject: key, action: action).sole
      assert_equal [ owner.id, key.public_id ], [ event.actor_id, event.metadata.fetch("public_id") ]
      refute event.to_json.include?(secret) || event.to_json.include?(key.secret_digest), "Credential exposed in audit"
    end

    # No browser cookies. Send the copied value only to this test's Puma.
    def read_topic(topic, secret)
      port = Capybara.current_session.server.port
      Net::HTTP.get_response(URI("http://localhost:#{port}/api/v1/topics/#{topic.id}"), "Authorization" => "Bearer #{secret}")
    end

    def assert_topic_read(topic, secret)
      response = read_topic(topic, secret)
      assert_equal "200", response.code
      data = JSON.parse(response.body).fetch("data")
      assert_equal [ topic.id, topic.name ], data.values_at("id", "name")
    end
end
