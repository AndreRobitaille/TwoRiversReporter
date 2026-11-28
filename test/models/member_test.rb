require "test_helper"

class MemberTest < ActiveSupport::TestCase
  # --- Title prefix stripping ---

  test "normalize_name strips Councilmember prefix" do
    assert_equal "John Smith", Member.normalize_name("Councilmember John Smith")
  end

  test "normalize_name strips Council Rep prefix" do
    assert_equal "Jane Doe", Member.normalize_name("Council Rep Jane Doe")
  end

  test "normalize_name strips Council Representative prefix" do
    assert_equal "Jane Doe", Member.normalize_name("Council Representative Jane Doe")
  end

  test "normalize_name strips Alderman prefix" do
    assert_equal "Bob Jones", Member.normalize_name("Alderman Bob Jones")
  end

  test "normalize_name strips Alderperson prefix" do
    assert_equal "Pat Lee", Member.normalize_name("Alderperson Pat Lee")
  end

  test "normalize_name strips Commissioner prefix" do
    assert_equal "Mary Clark", Member.normalize_name("Commissioner Mary Clark")
  end

  test "normalize_name strips Manager prefix" do
    assert_equal "Greg Hall", Member.normalize_name("Manager Greg Hall")
  end

  test "normalize_name strips Clerk prefix" do
    assert_equal "Sue White", Member.normalize_name("Clerk Sue White")
  end

  test "normalize_name strips Mr. prefix" do
    assert_equal "Tim Brown", Member.normalize_name("Mr. Tim Brown")
  end

  test "normalize_name strips Ms. prefix" do
    assert_equal "Lisa Green", Member.normalize_name("Ms. Lisa Green")
  end

  test "normalize_name strips Mrs. prefix" do
    assert_equal "Ann Black", Member.normalize_name("Mrs. Ann Black")
  end

  # --- Suffix stripping ---

  test "normalize_name strips (via telephone) suffix" do
    assert_equal "John Smith", Member.normalize_name("John Smith (via telephone)")
  end

  test "normalize_name strips (via phone) suffix" do
    assert_equal "John Smith", Member.normalize_name("John Smith (via phone)")
  end

  test "normalize_name strips (via Zoom) suffix" do
    assert_equal "John Smith", Member.normalize_name("John Smith (via Zoom)")
  end

  test "normalize_name strips (absent) suffix" do
    assert_equal "John Smith", Member.normalize_name("John Smith (absent)")
  end

  test "normalize_name strips (excused) suffix" do
    assert_equal "John Smith", Member.normalize_name("John Smith (excused)")
  end

  # --- Combined prefix + suffix ---

  test "normalize_name strips both prefix and suffix" do
    assert_equal "John Smith", Member.normalize_name("Councilmember John Smith (via Zoom)")
  end

  test "normalize_name strips Council Rep prefix with suffix" do
    assert_equal "Jane Doe", Member.normalize_name("Council Rep Jane Doe (via telephone)")
  end

  # --- Passthrough and edge cases ---

  test "normalize_name passes through normal names unchanged" do
    assert_equal "John Smith", Member.normalize_name("John Smith")
  end

  test "normalize_name squishes internal whitespace" do
    assert_equal "John Smith", Member.normalize_name("  John   Smith  ")
  end

  test "normalize_name handles nil input" do
    assert_equal "", Member.normalize_name(nil)
  end

  test "normalize_name handles empty string" do
    assert_equal "", Member.normalize_name("")
  end

  test "normalize_name is case-insensitive for prefixes" do
    assert_equal "John Smith", Member.normalize_name("COUNCILMEMBER John Smith")
  end

  test "normalize_name is case-insensitive for suffixes" do
    assert_equal "John Smith", Member.normalize_name("John Smith (VIA ZOOM)")
  end

  # --- resolve ---

  test "resolve finds existing member by exact normalized name" do
    member = Member.create!(name: "Doug Brandt")
    assert_equal member, Member.resolve("Doug Brandt")
  end

  test "resolve finds member by alias" do
    member = Member.create!(name: "Doug Brandt")
    MemberAlias.create!(member: member, name: "Douglas Brandt")
    assert_equal member, Member.resolve("Douglas Brandt")
  end

  test "resolve auto-aliases last-name-only when one match" do
    member = Member.create!(name: "Doug Brandt")
    resolved = Member.resolve("Brandt")

    assert_equal member, resolved
    assert MemberAlias.exists?(member: member, name: "Brandt")
  end

  test "resolve does not auto-alias last-name-only when multiple matches" do
    Member.create!(name: "Doug Brandt")
    Member.create!(name: "Susie Brandt")

    resolved = Member.resolve("Brandt")

    assert_equal "Brandt", resolved.name
    assert_not_equal "Doug Brandt", resolved.name
    assert_not MemberAlias.exists?(name: "Brandt")
  end

  test "resolve creates new member when no match" do
    assert_difference "Member.count", 1 do
      member = Member.resolve("Jane Doe")
      assert_equal "Jane Doe", member.name
    end
  end

  test "resolve handles Council Rep prefix and via telephone suffix together" do
    member = Member.create!(name: "John Smith")
    assert_equal member, Member.resolve("Council Rep John Smith (via telephone)")
  end

  test "resolve returns existing member without creating duplicates" do
    Member.create!(name: "Doug Brandt")

    assert_no_difference "Member.count" do
      Member.resolve("Doug Brandt")
    end
  end

  test "resolve is idempotent for auto-aliasing" do
    member = Member.create!(name: "Doug Brandt")

    first_resolve = Member.resolve("Brandt")
    assert_equal member, first_resolve

    assert_no_difference "MemberAlias.count" do
      second_resolve = Member.resolve("Brandt")
      assert_equal member, second_resolve
    end
  end

  test "resolve returns nil for blank input" do
    assert_nil Member.resolve("")
    assert_nil Member.resolve("   ")
  end

  test "resolve returns nil for nil input" do
    assert_nil Member.resolve(nil)
  end

  # --- merge_into! ---

  test "merge_into! moves votes to target" do
    source = Member.create!(name: "Merge Source #{SecureRandom.hex(4)}")
    target = Member.create!(name: "Merge Target #{SecureRandom.hex(4)}")
    meeting = Meeting.create!(body_name: "Common Council", starts_at: Time.current,
                              detail_page_url: "https://example.com/m-#{SecureRandom.hex(6)}")
    motion = Motion.create!(meeting: meeting, description: "Approve budget", outcome: "passed")
    Vote.create!(member: source, motion: motion, value: "yes")

    source.merge_into!(target)

    assert_equal 1, target.reload.votes.count
    assert_equal "yes", target.votes.first.value
    assert_not Member.exists?(source.id)
  end

  test "merge_into! moves committee_memberships to target" do
    source = Member.create!(name: "Merge Source #{SecureRandom.hex(4)}")
    target = Member.create!(name: "Merge Target #{SecureRandom.hex(4)}")
    committee = Committee.create!(name: "Committee #{SecureRandom.hex(4)}", committee_type: "city", status: "active")
    CommitteeMembership.create!(member: source, committee: committee, source: "admin_manual")

    source.merge_into!(target)

    assert_equal 1, target.reload.committee_memberships.count
    assert_equal committee, target.committee_memberships.first.committee
  end

  test "merge_into! moves civic positions to target" do
    source = Member.create!(name: "Merge Source #{SecureRandom.hex(4)}")
    target = Member.create!(name: "Merge Target #{SecureRandom.hex(4)}")
    MemberPosition.create!(
      member: source,
      kind: "city_manager",
      title: "City Manager",
      source: "official_website",
      source_url: "https://example.com/manager",
      verified_at: Time.current
    )

    source.merge_into!(target)

    assert_equal "City Manager", target.reload.current_position_title
  end

  test "merging a duplicate member preserves one civic relationship for the other person" do
    source = Member.create!(name: "Cam River")
    peer = Member.create!(name: "Parker Hill")
    target = Member.create!(name: "Cameron River")
    CivicRelationship.import_reviewed!(source, peer, kind: "spouse", sources: { "City biography" => "https://example.org/bio" })
    expected = CivicRelationship.import_reviewed!(target, peer, kind: "spouse", sources: {})

    source.merge_into!(target)

    assert_equal expected.id, CivicRelationship.for_member(peer).sole.id
    assert_equal({ "City biography" => "https://example.org/bio" }, expected.reload.sources)
    assert_equal target, expected.other_member(peer)
  end

  test "merge_into! moves meeting_attendances to target" do
    source = Member.create!(name: "Merge Source #{SecureRandom.hex(4)}")
    target = Member.create!(name: "Merge Target #{SecureRandom.hex(4)}")
    meeting = Meeting.create!(body_name: "Common Council", starts_at: Time.current,
                              detail_page_url: "https://example.com/m-#{SecureRandom.hex(6)}")
    MeetingAttendance.create!(member: source, meeting: meeting, status: "present", attendee_type: "voting_member")

    source.merge_into!(target)

    assert_equal 1, target.reload.meeting_attendances.count
    assert_equal meeting, target.meeting_attendances.first.meeting
  end

  test "merge_into! creates alias from source name" do
    source = Member.create!(name: "Merge Source #{SecureRandom.hex(4)}")
    target = Member.create!(name: "Merge Target #{SecureRandom.hex(4)}")

    source_name = source.name
    source.merge_into!(target)

    assert MemberAlias.exists?(member_id: target.id, name: source_name)
  end

  test "merge_into! moves existing aliases to target" do
    source = Member.create!(name: "Merge Source #{SecureRandom.hex(4)}")
    target = Member.create!(name: "Merge Target #{SecureRandom.hex(4)}")
    MemberAlias.create!(member: source, name: "Src Alias #{SecureRandom.hex(4)}")

    alias_name = source.member_aliases.first.name
    source_name = source.name
    source.merge_into!(target)

    assert MemberAlias.exists?(member_id: target.id, name: alias_name)
    assert MemberAlias.exists?(member_id: target.id, name: source_name)
  end

  test "merge_into! deduplicates matching votes for the same motion" do
    source = Member.create!(name: "Merge Source #{SecureRandom.hex(4)}")
    target = Member.create!(name: "Merge Target #{SecureRandom.hex(4)}")
    meeting = Meeting.create!(body_name: "Common Council", starts_at: Time.current,
                              detail_page_url: "https://example.com/m-#{SecureRandom.hex(6)}")
    motion = Motion.create!(meeting: meeting, description: "Approve budget", outcome: "passed")
    Vote.create!(member: source, motion: motion, value: "no")
    Vote.create!(member: target, motion: motion, value: "no")

    assert_difference "Vote.count", -1 do
      source.merge_into!(target)
    end

    assert_equal 1, target.reload.votes.count
    assert_equal "no", target.votes.first.value
  end

  test "merge_into! deduplicates matching attendance for the same meeting" do
    source = Member.create!(name: "Merge Source #{SecureRandom.hex(4)}")
    target = Member.create!(name: "Merge Target #{SecureRandom.hex(4)}")
    meeting = Meeting.create!(body_name: "Common Council", starts_at: Time.current,
                              detail_page_url: "https://example.com/m-#{SecureRandom.hex(6)}")
    MeetingAttendance.create!(member: source, meeting: meeting, status: "absent", attendee_type: "voting_member")
    MeetingAttendance.create!(member: target, meeting: meeting, status: "absent", attendee_type: "voting_member")

    assert_difference "MeetingAttendance.count", -1 do
      source.merge_into!(target)
    end

    assert_equal 1, target.reload.meeting_attendances.count
    assert_equal "absent", target.meeting_attendances.first.status
  end

  test "merge_into! cannot merge into self" do
    source = Member.create!(name: "Merge Source #{SecureRandom.hex(4)}")

    assert_raises(ArgumentError) do
      source.merge_into!(source)
    end
  end

  test "merge_into! preserves contradictory vote values and evidence bases" do
    source = Member.create!(name: "Synthetic source")
    target = Member.create!(name: "Synthetic target")
    meeting = Meeting.create!(detail_page_url: "https://example.test/merge-vote-conflict")
    motion = meeting.motions.create!(description: "Synthetic proposal")
    source_vote = motion.votes.create!(member: source, value: "absent", evidence_basis: "attendance_derived")
    target_vote = motion.votes.create!(member: target, value: "absent", evidence_basis: "explicit")
    [ { value: "absent", evidence_basis: "attendance_derived" }, { value: "yes", evidence_basis: "explicit" } ].each do |attributes|
      source_vote.update!(attributes)
      original = [ source_vote, target_vote ].map(&:attributes)
      error = assert_raises(ArgumentError) { source.reload.merge_into!(target.reload) }
      assert_match(/Conflicting votes/, error.message)
      assert_equal original, [ source_vote, target_vote ].map { |vote| vote.reload.attributes }
      assert Member.exists?(source.id)
      refute MemberAlias.exists?(name: source.name)
    end
  end

  test "merge_into! preserves contradictory attendance status type and capacity" do
    source = Member.create!(name: "Synthetic source")
    target = Member.create!(name: "Synthetic target")
    meeting = Meeting.create!(detail_page_url: "https://example.test/merge-attendance-conflict")
    source_attendance = meeting.meeting_attendances.create!(member: source, status: "present", attendee_type: "non_voting_staff", capacity: "Clerk")
    target_attendance = meeting.meeting_attendances.create!(member: target, status: "present", attendee_type: "non_voting_staff", capacity: "Clerk")
    [ { status: "absent" }, { attendee_type: "guest" }, { capacity: "Manager" } ].each do |change|
      source_attendance.update!(status: "present", attendee_type: "non_voting_staff", capacity: "Clerk")
      source_attendance.update!(change)
      original = [ source_attendance, target_attendance ].map(&:attributes)
      error = assert_raises(ArgumentError) { source.reload.merge_into!(target.reload) }
      assert_match(/Conflicting attendance/, error.message)
      assert_equal original, [ source_attendance, target_attendance ].map { |record| record.reload.attributes }
      assert Member.exists?(source.id)
      refute MemberAlias.exists?(name: source.name)
    end
  end

  test "merge_into! checks current records even when source associations were loaded earlier" do
    source = Member.create!(name: "Synthetic source")
    target = Member.create!(name: "Synthetic target")
    meeting = Meeting.create!(detail_page_url: "https://example.test/cached-merge-records")
    motion = meeting.motions.create!(description: "Synthetic proposal")
    source_vote = motion.votes.create!(member: source, value: "yes", evidence_basis: "explicit")
    motion.votes.create!(member: target, value: "yes", evidence_basis: "explicit")
    source_attendance = meeting.meeting_attendances.create!(member: source, status: "present", attendee_type: "voting_member")
    meeting.meeting_attendances.create!(member: target, status: "present", attendee_type: "voting_member")

    source.votes.load
    source_vote.update!(value: "no")
    error = assert_raises(ArgumentError) { source.merge_into!(target) }
    assert_match(/Conflicting votes/, error.message)
    assert_equal "no", source_vote.reload.value
    assert_equal 2, motion.votes.count

    source_vote.update!(value: "yes")
    source.meeting_attendances.load
    source_attendance.update!(status: "absent")
    error = assert_raises(ArgumentError) { source.merge_into!(target) }
    assert_match(/Conflicting attendance/, error.message)
    assert_equal "absent", source_attendance.reload.status
    assert_equal 2, motion.votes.count
    assert_equal 2, meeting.meeting_attendances.count
    assert Member.exists?(source.id)
  end
end
