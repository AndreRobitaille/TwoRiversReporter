require "test_helper"

class CivicConnectionsTest < ActionDispatch::IntegrationTest
  setup do
    @council = Committee.find_or_create_by!(name: "City Council") do |committee|
      committee.committee_type = "city"
      committee.status = "active"
    end
    @aging = Committee.find_or_create_by!(name: "Committee on Aging") do |committee|
      committee.committee_type = "city"
      committee.status = "active"
    end
    @official = Member.create!(name: "Robin Orchard")
    @spouse = Member.create!(name: "Cameron Orchard")
    @relationship = CivicRelationship.import_reviewed!(@spouse, @official, kind: "spouse",
      sources: { "Library report" => "https://example.org/library-report" })
  end

  test "a complete School Board replacement updates both linked profiles while a partial snapshot preserves service" do
    voting_minutes(@council, [ @official ], Date.current - 1.day)
    sources = roster_pages
    preview = CanonicalRosters::CivicRosters.new(fetcher: sources.method(:fetch)).call
    assert preview.changed?
    assert_nil Committee.find_by(name: CanonicalRosters::SchoolBoardSource::BODY)
    refresh(sources)

    get member_path(@official)
    assert_response :success
    assert_select "#civic-connections p", text: "Cameron Orchard is Robin Orchard’s spouse and serves on the Two Rivers School Board."
    assert_select "#civic-connections a[href=?]", member_path(@spouse), text: "Cameron Orchard"
    assert_select "#civic-connections a[href=?]", CanonicalRosters::SchoolBoardSource::URL
    get member_path(@spouse)
    assert_response :success
    assert_select "#civic-connections a[href=?]", member_path(@official), text: "Robin Orchard"
    assert_select "#civic-connections p", text: /serves on the City Council/

    board = Committee.find_by!(name: CanonicalRosters::SchoolBoardSource::BODY)
    service = @spouse.committee_memberships.find_by!(committee: board)
    source = CanonicalRosters::SchoolBoardSource::URL
    assert_raises(CanonicalRosters::Parser::Error) do
      refresh(sources.merge(source => sources.fetch(source).gsub(%r{<p>Cameron Orchard.*?</p>}, "")))
    end
    assert_nil service.reload.ended_on
    get member_path(@official)
    assert_select "#civic-connections p", text: /serves on the Two Rivers School Board/

    replaced = sources.merge(source => sources.fetch(source).sub(@spouse.name, "New Board Member"))
    refresh(replaced)
    assert_equal Date.current, service.reload.ended_on
    assert_equal "spouse", @relationship.reload.kind
    get member_path(@official)
    assert_select "#civic-connections p", text: "Cameron Orchard is Robin Orchard’s spouse and formerly served on the Two Rivers School Board."

    refresh(sources)
    get member_path(@official)
    assert_select "#civic-connections p", text: /serves on the Two Rivers School Board/
    assert_equal 1, @spouse.committee_memberships.current.where(committee: board).count

    SiteSetting.find_or_create_by!(singleton_guard: 0).update!(access_mode: "gated")
    get member_path(@official)
    assert_response :success
    assert_select "#civic-connections", count: 0
    assert_not_includes response.body, "Library report"
  end

  test "a canvass and an incomplete roll call leave Council service current until the minutes record a full turnover" do
    prior = voting_minutes(@council, [ @spouse, @official ], Date.current - 5.days)
    voting_minutes(@aging, [ @spouse ], Date.current - 200.days)
    position = @spouse.member_positions.create!(kind: "city_council", title: "City Council Member", source: "official_website",
      source_url: "https://example.org/stale-roster", verified_at: Time.current, ended_on: Date.current - 1.day)
    get member_path(@official)
    assert_select "#civic-connections p", text: "Cameron Orchard is Robin Orchard’s spouse and serves on the City Council."
    assert_select "#civic-connections a[href=?]", prior.source_url
    assert_select "#civic-connections a[href=?]", position.source_url, count: 0

    winners = [ "Council Winner One", "Council Winner Two", "Council Winner Three" ]
    CouncilElectionResult.create!(election_on: Date.current - 3.days, confirmed_on: Date.current - 2.days,
      candidate_names: [ @spouse.name, *winners ], winner_names: winners, source_url: "https://example.org/canvass")
    replacement = [ @official, *7.times.map { |index| Member.create!(name: "Council Member #{index}") } ]
    turnover = voting_minutes(@council, replacement, Date.current - 1.day,
      title: "City Council Re-Organizational Meeting")
    get member_path(@official)
    assert_select "#civic-connections p", text: /serves on the City Council/

    last_member = Member.create!(name: "Absent Council Member")
    turnover.meeting.meeting_attendances.create!(member: last_member, attendee_type: "voting_member", status: "excused")
    get member_path(@official)
    assert_select "#civic-connections p", text: /is a former City Council member/
    assert_select "#civic-connections a[href=?]", turnover.source_url
    assert_select "#civic-connections a[href=?]", member_path(@spouse)
  end

  test "stored School Board minutes take precedence over fallback and stop external roster checks" do
    sources = roster_pages
    refresh(sources)
    board = Committee.find_by!(name: CanonicalRosters::SchoolBoardSource::BODY)
    record = voting_minutes(board, [ @spouse ], Date.current - 1.day)
    @spouse.committee_memberships.find_by!(committee: board).update!(ended_on: Date.current)

    external_fetch = ->(*) { flunk "A covered board should use stored minutes" }
    result = CanonicalRosters::CivicRosters.new(fetcher: external_fetch, dry_run: false).call

    assert_not result.changed?
    get member_path(@official)
    assert_select "#civic-connections p", text: /serves on the Two Rivers School Board/
    assert_select "#civic-connections a[href=?]", record.source_url
    assert_select "#civic-connections a[href=?]", CanonicalRosters::SchoolBoardSource::URL, count: 0
  end

  test "the May board check prefers a complete public roll call in minutes over the agenda" do
    travel_to Time.zone.local(2027, 5, 15, 9) do
      refresh(roster_pages)
      board = Committee.find_by!(name: CanonicalRosters::SchoolBoardSource::BODY)
      voting_minutes(board, [ @spouse ], Date.new(2027, 4, 13))
      names = [ @spouse.name, "Parker Hill", "Morgan Birch", "Jesse Spruce", "Rene Maple", "Leslie Pine", "Avery Cedar" ]
      agenda = school_document(1, 700, names)
      incomplete_minutes = school_document(55, 701, names.take(6))
      empty_agenda = school_document(1, 700, names.take(6))
      assert_raises(CanonicalRosters::Parser::Error) { refresh_may_documents([ empty_agenda, incomplete_minutes ]) }
      get member_path(@official)
      assert_select "#civic-connections p", text: /serves on the Two Rivers School Board/

      refresh_may_documents([ agenda, incomplete_minutes ])
      get member_path(@official)
      assert_select "#civic-connections a[href=?]", "#{CanonicalRosters::SchoolBoardMaySource::DOCUMENT_PREFIX}700/"

      adopted_minutes = school_document(55, 701, [ "Riley Oak", *names.drop(1) ])
      refresh_may_documents([ agenda, adopted_minutes ])
      get member_path(@official)
      assert_select "#civic-connections p", text: /formerly served on the Two Rivers School Board/
      assert_select "#civic-connections a[href=?]", "#{CanonicalRosters::SchoolBoardMaySource::DOCUMENT_PREFIX}701/"

      saved = voting_minutes(board, [ @spouse ], Date.new(2027, 5, 13))
      external_fetch = ->(*) { flunk "A board with May minutes should use its stored record" }
      result = CanonicalRosters::CivicRosters.new(fetcher: external_fetch, dry_run: false, may_on: Date.current).call
      assert_not result.changed?
      get member_path(@official)
      assert_select "#civic-connections p", text: /serves on the Two Rivers School Board/
      assert_select "#civic-connections a[href=?]", saved.source_url
    end
  end

  test "an Aging Committee departure preserves a citizen seat as history" do
    record = voting_minutes(@aging, [ @spouse, @official ], Date.current - 1.day)
    source = record.source_url
    service = @spouse.committee_memberships.create!(committee: @aging, role: "member",
      position_title: "Citizen Member", source: "admin_manual", source_url: source)
    @official.committee_memberships.create!(committee: @aging, role: "member",
      position_title: "City Council Representative", source: "admin_manual", source_url: source)
    @relationship.update!(kind: "former_spouse")
    get member_path(@official)
    assert_select "#civic-connections p", text: /former spouse.*holds a citizen seat on the Committee on Aging/
    assert_select "#civic-connections a[href=?]", source

    service.update!(ended_on: Date.current, source_url: "https://example.org/aging-departure-minutes")
    get member_path(@official)
    assert_select "#civic-connections p", text: /former spouse.*formerly served on the Committee on Aging/
    assert_select "#civic-connections a[href=?]", service.source_url
    assert @official.committee_memberships.current.exists?(committee: @aging, position_title: "City Council Representative")
  end

  private

  def refresh(sources)
    CanonicalRosters::CivicRosters.new(fetcher: sources.method(:fetch), dry_run: false).call
  end

  def school_document(type, id, names)
    roll_call = if type == 1
      "B. Roll Call: Commissioners #{names.join(', ')}"
    else
      "B. Present: #{names[0...-1].join(', ')} (virtual-5:45 pm). Excused: #{names.last}."
    end
    { "DocumentType" => type, "Id" => id, "Html" => "<p>#{roll_call}</p>" }
  end

  def refresh_may_documents(documents)
    source = CanonicalRosters::SchoolBoardMaySource
    pages = {
      "#{source::MEETINGS_URL}?month=5&year=2027&surroundingmonths=1" =>
        [ { "Name" => "Regular Board Meeting - May 10 2027", "MeetingDate" => "2027-05-10", "Published" => true, "Id" => 3 } ].to_json,
      "#{source::MEETINGS_URL}/3/meetingDocuments" =>
        { "MeetingDateFormatted" => "May 10, 2027", "Documents" => documents }.to_json
    }
    CanonicalRosters::CivicRosters.new(fetcher: pages.method(:fetch), dry_run: false, may_on: Date.current).call
  end

  def voting_minutes(committee, people, date, title: committee.name)
    meeting = committee.meetings.create!(body_name: title, starts_at: date.in_time_zone.change(hour: 12),
      status: "held", meeting_type: "regular", detail_page_url: "https://example.org/meeting/#{title.parameterize}/#{date}")
    people.each do |member|
      meeting.meeting_attendances.create!(member: member, attendee_type: "voting_member", status: "present")
    end
    meeting.meeting_documents.create!(document_type: "minutes_pdf", source_url: "#{meeting.detail_page_url}.pdf",
      extracted_text: "Official minutes and recorded roll call for #{title}.")
  end

  def roster_pages
    school = [ "President", "Vice President", "Treasurer", "Clerk", "Commissioner", "Commissioner", "Commissioner" ]
    school_rows = school.each_with_index.map do |title, index|
      name = index == 4 ? @spouse.name : "School Board Member #{index}"
      "<p>#{name} - #{title} <a href='mailto:board@example.org'>Email</a></p>"
    end
    {
      CanonicalRosters::SchoolBoardSource::URL => "<div class='tile'><a id='item-title-119'>Welcome</a>#{school_rows.join}</div>"
    }
  end
end
