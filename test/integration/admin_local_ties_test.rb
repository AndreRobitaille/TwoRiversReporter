require "test_helper"

class AdminLocalTiesTest < ActionDispatch::IntegrationTest
  setup do
    @first = Member.create!(name: "Alex Alder")
    @second = Member.create!(name: "Jordan Alder")
    @unrelated = Member.create!(name: "Robin Oak")
    @tie = CivicRelationship.import_reviewed!(@first, @second, kind: "spouse",
      sources: { "City biography" => "https://example.org/city-bio" })
  end

  test "an admin can hide a tie from both profiles and the seed preserves the correction" do
    get member_path(@first)
    assert_select "#civic-connections p", text: /Jordan Alder/
    assert_select "#civic-connections details:not([open])", count: 1
    assert_select "#civic-connections details a[href=?]", "https://example.org/city-bio"
    get member_path(@second)
    assert_select "#civic-connections p", text: /Alex Alder/

    admin = User.create!(email_address: "local-ties-editor@example.test", admin: true, status: "active")
    sign_in_as_admin(admin)
    get edit_admin_member_civic_relationship_path(@second, @tie)
    assert_response :success
    patch admin_member_civic_relationship_path(@second, @tie),
      params: { civic_relationship: { kind: "former_spouse", published: "0" } }
    assert_redirected_to admin_member_path(@second, anchor: "local-ties")
    assert_equal "former_spouse", @tie.reload.kind
    assert_not @tie.published?
    assert_equal @tie.id, AuditEvent.where(actor: admin, action: "civic_relationship.update").sole.subject_id

    CivicRelationship.import_reviewed!(@first, @second, kind: "spouse", sources: {})
    assert_not @tie.reload.published?
    assert_equal "former_spouse", @tie.kind
    [ @first, @second ].each do |member|
      get member_path(member)
      assert_response :success
      assert_select "#civic-connections", count: 0
      assert_not_includes response.body, "https://example.org/city-bio"
    end
    get admin_member_path(@first)
    assert_select "#local-ties td", text: "Hidden"
  end

  test "unrelated member routes and ordinary accounts cannot edit the pair" do
    sign_in_as_admin(User.create!(email_address: "tie-admin@example.test", admin: true, status: "active"))
    get edit_admin_member_civic_relationship_path(@first, @tie)
    assert_response :success
    assert_no_difference "AuditEvent.count" do
      patch admin_member_civic_relationship_path(@unrelated, @tie),
        params: { civic_relationship: { kind: "former_spouse", published: "0" } }
      assert_redirected_to root_path
      assert_equal "That record could not be found.", flash[:alert]
    end
    sign_in_as(User.create!(email_address: "tie-reader@example.test", status: "active"))
    assert_no_difference "AuditEvent.count" do
      patch admin_member_civic_relationship_path(@first, @tie),
        params: { civic_relationship: { kind: "former_spouse", published: "0" } }
      assert_redirected_to root_path
    end
    assert @tie.reload.published?
    assert_equal "spouse", @tie.kind
  end

  test "a reversed duplicate or an invalid source leaves saved evidence intact" do
    sign_in_as_admin(User.create!(email_address: "tie-source-editor@example.test", admin: true, status: "active"))
    assert_no_difference "CivicRelationship.count" do
      post admin_member_civic_relationships_path(@second),
        params: { civic_relationship: { related_member_id: @first.id, kind: "spouse", published: "1" } }
      assert_response :unprocessable_entity
      assert_select "[role=alert]", text: /This local tie already exists/
    end
    assert_no_difference "AuditEvent.count" do
      patch admin_member_civic_relationship_path(@first, @tie),
        params: { civic_relationship: { kind: "former_spouse", published: "1",
          source_rows: { "0" => { label: "Changed source", url: "http://example.org/changed" } } } }
      assert_response :unprocessable_entity
      assert_select "[role=alert]", text: /HTTPS/
      assert_select 'input[value="http://example.org/changed"]'
    end
    assert_equal({ "City biography" => "https://example.org/city-bio" }, @tie.reload.sources)
    assert_equal "spouse", @tie.kind
  end
end
