module ResidentContent
  # Exact known names/aliases or an unambiguous surname link a source speaker.
  # Never create a person or infer a Council role while reading a profile.
  class RecordedActions
    def initialize(member, period:)
      @member, @period = member, period
    end

    def call(limit: nil)
      periods = @period.selected ? [ @period.selected ] : @period.selectable
      return [] if periods.empty?
      ranges = periods.map { |period| period.started_on..(period.ended_on || Date.current) }
      start_date = ranges.map(&:begin).min
      end_date = ranges.map(&:end).max
      stages = CouncilIssueReview.from_minutes.where(status: "completed").where(
        "EXISTS (SELECT 1 FROM jsonb_array_elements(council_issue_reviews.data->'actions') action " \
        "WHERE action->>'occurred_on' BETWEEN ? AND ?)", start_date.iso8601, end_date.iso8601)
      rows = stages.includes(meeting_document: :meeting).flat_map do |stage|
        actions = stage.data.fetch("actions", []).select do |action|
          date = Date.iso8601(action.fetch("occurred_on"))
          ranges.any? { |range| range.cover?(date) } && member_speaker?(action.fetch("speaker"))
        end
        next [] if actions.empty?
        citation = stage.current_citation
        next [] unless citation

        topics = Topic.approved.where(id: actions.flat_map { |action| action.fetch("topic_ids") }).index_by(&:id)
        actions.filter_map do |action|
          related = action.fetch("topic_ids").filter_map { |id| topics[id] }
          next if related.empty?
          { evidence: action, citation: citation, meeting: stage.meeting_document.meeting, topics: related, review: stage }
        end
      end
      covered = rows.map { |row| [ row.fetch(:meeting).id, row.dig(:evidence, "agenda_item_id") ] }.to_set
      motion_sources = CouncilProfiles::SavedMotionEvidence.for_periods(periods, batch_size: (4 if limit)) do |mover|
        member_speaker?(mover)
      end
      motion_sources.each do |source|
        # Sources arrive newest first. Still check other meetings on the last
        # included date so the preview uses the same ordering as the full list.
        if limit && rows.size >= limit
          last_example = newest(rows)[limit - 1]
          break if last_example && source.summary.meeting.starts_at.to_date.iso8601 < last_example.dig(:evidence, "occurred_on")
        end

        source.actions.each do |row|
          action = row.fetch(:evidence)
          next unless ranges.any? { |range| range.cover?(Date.iso8601(action.fetch("occurred_on"))) }
          next unless member_speaker?(action.fetch("speaker"))
          next if covered.include?([ row.fetch(:meeting).id, action.fetch("agenda_item_id") ])
          rows << row
        end
      end
      ordered = newest(rows)
      with_decisions(limit ? ordered.first(limit) : ordered)
    end

    private

    def newest(rows)
      rows.uniq { |row| row.fetch(:evidence).except("agenda_item_id", "topic_ids") }
        .sort_by { |row| [ row.dig(:evidence, "occurred_on"), row.fetch(:meeting).id ] }.reverse
    end

    def with_decisions(rows)
      motions_by_action = rows.filter_map do |row|
        evidence = row.fetch(:evidence)
        wording = evidence.fetch("quote")[/\A.+?\bmade a motion\s+(.+)\z/i, 1]
        next unless wording && evidence["agenda_item_id"]

        [ row, normalize_motion("Motion #{wording}") ]
      end
      return rows if motions_by_action.empty?

      items = motions_by_action.map { |row, _| row.dig(:evidence, "agenda_item_id") }
      motions = Motion.where(agenda_item_id: items).group_by { |motion| [ motion.meeting_id, motion.agenda_item_id ] }
      motions_by_action.each do |row, wording|
        key = [ row.fetch(:meeting).id, row.dig(:evidence, "agenda_item_id") ]
        matches = motions.fetch(key, []).select { |motion| normalize_motion(motion.description) == wording }
        row[:decision] = matches.sole.outcome if matches.one?
      end
      rows
    end

    def normalize_motion(wording)
      wording.to_s.squish.downcase.sub(/[.!?]\z/, "")
    end

    def member_speaker?(speaker)
      @speaker_matches ||= {}
      @speaker_matches.fetch(speaker) { @speaker_matches[speaker] = resolve_speaker(speaker) == @member.id }
    end

    def resolve_speaker(speaker)
      @people ||= Member.includes(:member_aliases).to_a
      normalized = Member.normalize_name(speaker).downcase
      exact = @people.select do |person|
        ([ person.name ] + person.member_aliases.map(&:name)).any? { |name| name.downcase == normalized }
      end
      return exact.sole.id if exact.one?
      return if exact.any? || normalized.split.size != 1

      candidates = @people.select { |person| person.name.split.last&.downcase == normalized }
      candidates.sole.id if candidates.one?
    end
  end
end
