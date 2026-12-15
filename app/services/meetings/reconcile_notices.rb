module Meetings
  # Review specific IDs only. Never delete or move source records, or decide
  # between competing agendas. Discovery and replay share the withdrawal path.
  class ReconcileNotices
    def self.call(superseded_id: nil, canonical_id: nil, cancelled_id: nil, dry_run: true)
      report = {}
      Meeting.transaction(requires_new: true) do
        if superseded_id || canonical_id
          old, current = Meeting.where(id: [ superseded_id, canonical_id ]).order(:id).lock.index_by(&:id)
            .fetch_values(superseded_id, canonical_id)
          unless old.superseded_by_id == current.id
            raise ArgumentError, "Expected an empty superseded notice and its agenda-backed replacement" unless replaceable?(old, current)

            old.update!(superseded_by: current)
            report[:supersede] = [ old.id, current.id ]
          end
        end
        if cancelled_id
          meeting = Meeting.current_notices.lock("FOR NO KEY UPDATE").find(cancelled_id)
          changes = Topics::WithdrawCancelledBriefings.call(meeting)
          report[:withdraw] = { meeting_id: meeting.id, briefings: changes } if changes.any?
        end
        raise ActiveRecord::Rollback if dry_run
      end
      report
    end

    def self.replaceable?(old, current)
      old.starts_at != current.starts_at && !old.cancelled? && !current.cancelled? &&
        !old.superseded_by_id && !current.superseded_by_id && !Meeting.exists?(superseded_by_id: old.id) &&
        old.same_city_event?(current.detail_page_url, current.starts_at, current.identity_group) &&
        current.meeting_documents.exists?(document_type: "agenda_pdf") &&
        WindowDuplicateCleanup::USEFUL_ASSOCIATIONS.none? { |name| old.public_send(name).exists? } &&
        !TopicAppearance.exists?(meeting_id: old.id) && !TopicBriefing.exists?(triggering_meeting_id: old.id)
    end
    private_class_method :replaceable?
  end
end
