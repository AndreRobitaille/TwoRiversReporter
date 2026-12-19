module ResidentContent
  class MeetingSelection
    def self.catalog(scope = Meeting.all)
      records = scope.current_notices.includes(:committee).to_a
      [ MeetingDocument, MeetingSummary ].each do |model|
        association = model == MeetingDocument ? :meeting_documents : :meeting_summaries
        ActiveRecord::Associations::Preloader.new(records: records, associations: association,
          scope: model.select(:id, :meeting_id)).call
      end
      canonical(records)
    end

    def self.search(query, &block)
      matches = Meeting.search_multi(query, public_topics_only: true, agenda_titles: true, &block).except(:includes).to_a
      return Meeting.none if matches.empty?

      # A cancellation or a more complete listing may not contain the search
      # words. Resolve all listings at the matched times, then keep only the
      # matched identities. The catalog reads just IDs for content presence.
      keys = matches.map(&:duplicate_identity_key).to_set
      candidates = Meeting.where(starts_at: matches.map(&:starts_at).uniq)
      ids = catalog(candidates).filter_map { |meeting| meeting.id if keys.include?(meeting.duplicate_identity_key) }
      Meeting.where(id: ids).order(starts_at: :desc, id: :desc)
    end

    def self.canonical(meetings)
      meetings.group_by(&:duplicate_identity_key).values.map { |group| Meeting.preferred_duplicate(group) }
    end

    def self.preferred_summary(meeting)
      return if meeting.cancelled?

      meeting.meeting_summaries.select { |summary| summary.published? && (summary.content.present? || summary.generation_data.present?) }
        .min_by { |summary| [ MeetingSummary::SUMMARY_TYPES.index(summary.summary_type) || 99,
          -(summary.updated_at || summary.created_at || Time.at(0)).to_r, summary.id ] }
    end
  end
end
