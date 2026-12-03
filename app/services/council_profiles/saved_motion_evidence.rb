module CouncilProfiles
  # Adapts existing minutes analysis to the shared comparison contract. No
  # extraction record or provider request is needed to read these actions.
  class SavedMotionEvidence < SavedMeetingEvidence
    def self.for_periods(periods, batch_size: nil)
      return [] if periods.empty?
      starts_at = periods.map(&:started_on).min.beginning_of_day
      ends_at = periods.map { |period| period.ended_on || Date.current }.max.end_of_day
      summaries = MeetingSummary.published.where(summary_type: "minutes_recap").joins(:meeting)
        .where(meetings: { starts_at: starts_at..ends_at }).order("meetings.starts_at DESC").select do |summary|
        # Validation in #actions can remove a mover but never adds or renames one.
        Array(summary.generation_data&.dig("item_details")).any? do |item|
          next false unless item.is_a?(Hash) && item["motion"].is_a?(Hash)

          mover = item["motion"]["mover"]
          mover.is_a?(String) && mover.present? && yield(mover)
        end
      end
      return [] if summaries.empty?

      summaries.each_slice(batch_size || summaries.size).lazy.flat_map do |batch|
        ActiveRecord::Associations::Preloader.new(records: batch, associations: {
          meeting: [ :meeting_summaries, :meeting_documents, { agenda_items: [ :parent, :topics ] } ]
        }).call
        batch.filter_map do |summary|
          document = summary.meeting.meeting_documents.select { |doc| doc.document_type.in?(%w[minutes_pdf minutes_html]) && doc.extracted_text.present? }
            .max_by { |doc| [ doc.document_type == "minutes_pdf" ? 1 : 0, doc.updated_at, doc.id ] }
          new(summary, document) if document
        end
      end
    end

    def input_key
      Digest::SHA256.hexdigest([ "saved_minutes_motion_v1", meeting_document.id, snapshot.fetch("source_version") ].to_json)
    end

    def reference
      { "meeting_summary_id" => summary.id, "meeting_document_id" => meeting_document.id, "source_key" => input_key }
    end

    def actions
      citation = current_citation
      return [] unless citation
      meeting = summary.meeting
      data = summary.generation_data
      return [] unless data.is_a?(Hash)
      validator = Ai::MeetingAnalysisEvidenceValidator.new(document_text: meeting_document.extracted_text,
        motion_context: nil, participant_context: Meetings::ParticipantsContextBuilder.new(meeting).build)
      items = meeting.agenda_items.select(&:substantive?)
      details = Topics::ItemDetailsMatcher.new(items, data["item_details"]).build
      items.filter_map do |item|
        detail = details[item.id]
        next unless detail && detail["motion"].is_a?(Hash) && detail["motion_evidence"].is_a?(Hash)
        speaker = detail.dig("motion", "mover")
        quote = detail.dig("motion_evidence", "mover")
        next unless validator.supported_mover?(speaker, quote)
        quote = quote.split.join(" ")
        next unless ResidentContent::OfficialProfile.substantive_description?(item.display_context_title) &&
          ResidentContent::OfficialProfile.substantive_description?(quote)
        topics = item.topics.select { |topic| topic.status == "approved" }
        next if topics.empty?

        kind = quote.match?(/\bamended\s+(?:his|her|their)\s+motion\b/i) ? "amendment" : "proposal"
        label = kind == "amendment" ? "Amended a motion on" : "Made a motion on"
        title = item.title.to_s.sub(/\A\d{2}-\d{3}\s+/, "")
        evidence = { "agenda_item_id" => item.id, "topic_ids" => topics.map(&:id), "speaker" => speaker,
          "agenda_title" => item.display_context_title,
          "kind" => kind, "summary" => "#{label}: #{title}".truncate(180, separator: " "),
          "occurred_on" => meeting.starts_at.to_date.iso8601, "quote" => quote }
        { evidence: evidence, meeting: meeting, topics: topics, citation: citation, review: self }
      end
    end

    private

    alias_method :records, :actions

    def summary_types
      %w[minutes_recap]
    end

    def document_types
      %w[minutes_pdf minutes_html]
    end
  end
end
