# The City publishes one BIDC/CDA meeting, sometimes with separate votes on the
# same proposal. Keep the meeting, motions and individual ballots as published.
module DevelopmentBoards
  NAMES = { "BIDC" => "Business and Industrial Development Committee", "CDA" => "Community Development Authority" }.freeze
  BIDC = /business (?:and |& )?industrial development committee|BIDC/i
  CDA = /community development authority|CDA/i

  def self.joint?(title)
    title.to_s.match?(BIDC) && title.match?(CDA)
  end

  def self.joint_meetings
    Meeting.where("body_name ~* ? AND body_name ~* ?", BIDC.source, CDA.source)
  end

  def self.reconcile_rosters
    Committee.where(name: NAMES.values).order(:id).each { |board| Committees::MembershipReconciler.call(board) }
  end

  def self.meetings_for(board)
    NAMES.value?(board.name) ? board.meetings.or(joint_meetings) : board.meetings
  end

  def self.attendance_for(records, board)
    code = NAMES.key(board.name)
    return records.where(meeting_id: board.meetings.select(:id)) unless code

    solo = board.meetings.where.not(id: joint_meetings.select(:id))
    records.where(meeting_id: solo.select(:id)).or(records.where(meeting_id: joint_meetings.select(:id)).where("jsonb_exists(board_statuses, ?)", code))
  end

  # A joint meeting's primary committee is its calendar listing, not the owner
  # of unassigned business. Leave unclear items on the shared meeting only.
  def self.for_board(records, board)
    return records.where(meeting_id: board.meetings.select(:id)) unless NAMES.value?(board.name)

    solo = board.meetings.where.not(id: joint_meetings.select(:id))
    records.where(acting_committee_id: board.id, meeting_id: joint_meetings.select(:id)).or(records.where(meeting_id: solo.select(:id)))
  end
end
