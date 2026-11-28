module Minutes
  class VotingRecord
    TYPES = %w[minutes_pdf minutes_html].freeze

    def self.covered?(body, since: nil)
      scope = meetings(body)
      scope = scope.where(starts_at: since.beginning_of_day..) if since
      scope.where(id: MeetingAttendance.voting_members.select(:meeting_id)).exists?
    end

    def self.latest_for(member, body)
      rows = member.meeting_attendances.voting_members.select(:meeting_id)
      minutes_for(meetings(body).where(id: rows))
    end

    def self.council_turnover_after(date)
      full_roll_calls = MeetingAttendance.voting_members.group(:meeting_id).having("COUNT(*) = 9").select(:meeting_id)
      reorganizations = meetings("City Council").where(id: full_roll_calls)
        .where("meetings.body_name ~* ?", "re-?organizational")
        .where("meetings.starts_at > ?", date.end_of_day)
      minutes_for(reorganizations)
    end

    def self.meetings(body)
      Meeting.joins(:committee).where(committees: { name: body })
        .where(starts_at: ..Time.current).where.not(status: "cancelled")
        .where(id: documents.select(:meeting_id))
    end

    def self.minutes_for(meetings)
      meeting = meetings.order(starts_at: :desc, id: :desc).first
      documents.where(meeting: meeting).order(:document_type, :id).first if meeting
    end

    def self.documents
      MeetingDocument.where(document_type: TYPES).where.not(extracted_text: [ nil, "" ])
        .where.not(source_url: [ nil, "" ])
    end

    private_class_method :meetings, :minutes_for, :documents
  end
end
