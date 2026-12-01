module Meetings
  class AgendaPreviewRecovery
    WITHDRAWAL_ACTION = "meeting_summary.topic_context_withdrawn"
    WITHDRAWAL_ACTIONS = [ WITHDRAWAL_ACTION, "meeting_summary.source_withdrawn", "meeting_summary.facts_withdrawn" ].freeze
    ATTEMPT_ACTION = "meeting_summary.agenda_recovery_attempted"
    RECENT_WINDOW = 21.days
    RETRY_DELAY = 12.hours
    MAX_ATTEMPTS_PER_WITHDRAWAL = 2
    MAX_DAILY_ATTEMPTS = 10

    Request = Data.define(:agenda_document, :summary_version)

    def self.enqueue_missed
      MeetingSummary.where(summary_type: "agenda_preview").where.not(evidence_withdrawn_at: nil)
        .joins(:meeting).where(meetings: { starts_at: RECENT_WINDOW.ago.. })
        .find_each { |summary| new(summary).enqueue }
    end

    def self.claim(meeting)
      summary = meeting.meeting_summaries.find_by(summary_type: "agenda_preview")
      new(summary).claim if summary
    end

    def self.current_agenda(meeting, summary)
      agenda = meeting.latest_document("agenda_pdf")
      return unless agenda&.source_url.present? && agenda.extracted_text.present?
      return if SummarizeMeetingJob.summary_target_for(meeting).first

      catalog = summary.generation_data&.fetch("source_catalog", nil)
      return unless catalog.is_a?(Array) && catalog.any? { |source| source.is_a?(Hash) && source["document_id"] == agenda.id }

      agenda if Topics::GenerationEvidence.sources_current?(catalog)
    end

    def self.publishable?(meeting, agenda)
      !meeting.cancelled? && !meeting.meeting_summaries.published.exists? &&
        SummarizeMeetingJob.summary_target_for(meeting).first.nil? &&
        meeting.latest_document("agenda_pdf")&.id == agenda.id
    end

    def initialize(summary)
      @summary = summary
    end

    def enqueue
      return unless pending_recovery

      Rails.error.handle { SummarizeMeetingJob.perform_later(@summary.meeting_id, mode: :agenda_preview_recovery) }
    end

    def claim
      # Reserve a durable attempt before provider work, shared by immediate and
      # nightly dispatch. The lock only covers admission, across all workers.
      AuditEvent.transaction do
        AuditEvent.connection.execute("SELECT pg_advisory_xact_lock(hashtextextended('agenda-preview-recovery', 0))")
        @summary = MeetingSummary.lock("FOR NO KEY UPDATE").find_by(id: @summary.id)
        next unless @summary

        withdrawal, agenda = pending_recovery
        next unless withdrawal && agenda
        next if AuditEvent.where(action: ATTEMPT_ACTION, created_at: Time.current.all_day).count >= MAX_DAILY_ATTEMPTS

        AuditEvent.record!(actor: nil, action: ATTEMPT_ACTION, subject: @summary, label: withdrawal.subject_label,
          metadata: { actor_type: "system", withdrawal_audit_id: withdrawal.id, document_id: agenda.id })
        Request.new(agenda_document: agenda, summary_version: SummaryPublication.version(@summary))
      end
    end

    private

    def pending_recovery
      return unless @summary.summary_type == "agenda_preview" && !@summary.published?

      meeting = @summary.meeting
      return unless meeting.starts_at && meeting.starts_at >= RECENT_WINDOW.ago
      return if meeting.cancelled? || meeting.meeting_summaries.published.exists?

      events = AuditEvent.where(subject: @summary)
      withdrawal = events.where(action: WITHDRAWAL_ACTIONS).order(id: :desc).first
      return unless withdrawal&.action == WITHDRAWAL_ACTION

      attempts = events.where(action: ATTEMPT_ACTION)
        .where("metadata @> ?::jsonb", { withdrawal_audit_id: withdrawal.id }.to_json)
      return if attempts.count >= MAX_ATTEMPTS_PER_WITHDRAWAL || attempts.where(created_at: RETRY_DELAY.ago..).exists?

      agenda = self.class.current_agenda(meeting, @summary)
      [ withdrawal, agenda ] if agenda
    end
  end
end
