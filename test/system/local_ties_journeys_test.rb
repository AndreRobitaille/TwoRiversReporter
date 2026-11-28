require "application_system_test_case"

class LocalTiesJourneysTest < ApplicationSystemTestCase
  test "an editor creates and corrects a two-way Local tie whose sources start closed" do
    editor = User.create!(email_address: "local-ties-browser@example.test", status: "active", admin: true)
    editor.passkey_credentials.create!(external_id: "local-ties-fixture", public_key: "fixture", sign_count: 0)
    first = Member.create!(name: "Casey Plum")
    second = Member.create!(name: "Jamie Plum")
    sign_in_by_email(editor)

    page.driver.browser.manage.window.resize_to(390, 844)
    visit admin_member_path(first)
    click_link "Add local tie"
    select second.name, from: "Other person"
    fill_in "Source 1 label", with: "Reviewed source"
    fill_in "Source 1 URL", with: "https://example.org/reviewed-tie"
    click_button "Save local tie"
    assert_text "Local tie saved."
    assert_selector "#local-ties", text: "Shown on both profiles"

    visit member_path(second)
    within "#civic-connections" do
      assert_link first.name, href: member_path(first)
      assert_text "is Jamie Plum’s spouse."
      assert_no_selector "details[open]"
      assert_no_link "Reviewed source"
      find("summary", text: "Sources for this connection").click
      assert_link "Reviewed source", href: "https://example.org/reviewed-tie"
    end

    visit admin_member_path(second)
    within("#local-ties") { click_link "Edit", exact: true }
    select "Former spouse", from: "Relationship"
    fill_in "Source 1 label", with: "Corrected source"
    click_button "Save local tie"
    assert_text "Local tie saved."
    visit member_path(first)
    assert_selector "#civic-connections", text: "Jamie Plum is Casey Plum’s former spouse."
    assert_no_selector "#civic-connections details[open]"
    find("#civic-connections summary").click
    assert_link "Corrected source", href: "https://example.org/reviewed-tie"
  end
end
