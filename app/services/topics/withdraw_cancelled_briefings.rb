module Topics
  # Called in the same transaction as discovery or a reviewed notice replay.
  # The agenda remains valid evidence of what was proposed. A briefing based
  # on it can no longer tell residents what to expect.
  class WithdrawCancelledBriefings
    def self.call(meeting)
      raise ArgumentError, "Expected a canceled meeting" unless meeting.cancelled?

      Topic.uncached do
        owners = TopicAppearance.where(meeting_id: meeting.id).select(:topic_id)
        receipt = { source_catalog: [ { meeting_id: meeting.id } ] }
        affected = TopicBriefing.where(triggering_meeting_id: meeting.id)
          .or(TopicBriefing.where("generation_data @> ?::jsonb", receipt.to_json))
          .or(TopicBriefing.where("generation_data @> ?::jsonb", { evidence_manifest: { meeting_id: meeting.id } }.to_json))

        # Include first publication and upcoming agenda context that did not
        # contribute a document citation. Re-read after waiting for generators.
        Topic.where(id: owners).or(Topic.where(id: affected.select(:topic_id))).order(:id).lock.load
        linked = TopicBriefing.where(topic_id: owners)
          .where("topic_briefings.updated_at <= ?", meeting.updated_at)
          .where("EXISTS (SELECT 1 FROM topic_appearances a WHERE a.topic_id = topic_briefings.topic_id
            AND a.meeting_id = ? AND a.created_at <= topic_briefings.updated_at)", meeting.id)
        affected.or(linked).published.order(:id).map do |briefing|
          AuditEvent.record!(actor: nil, action: "topic_briefing.meeting_cancelled", subject: briefing,
            label: "Topic: #{briefing.topic.name}", metadata: { actor_type: "system", meeting_id: meeting.id,
              source_url: meeting.detail_page_url, starts_at: meeting.starts_at })
          briefing.update!(evidence_withdrawn_at: Time.current, withdrawal_correction: nil)
          images = GeneratedImage.where(source_briefing_id: briefing.id, status: %w[pending processing ready failed])
          ids = images.pluck(:id)
          images.update_all(status: "superseded", failure_reason: "Supporting briefing withdrawn", updated_at: Time.current)
          { topic_id: briefing.topic_id, briefing_id: briefing.id, image_ids: ids }
        end
      end
    end
  end
end
