module ResidentContent
  # Compare recorded ballots, never infer a vote from attendance or an outcome.
  class PeerVotes
    # A missing ballot can only affect the majority if it could close the margin.
    COUNCIL_SEATS = 9

    Split = Data.define(:motion, :own, :yes, :no, :side, :topic) do
      def same_side
        own == "yes" ? yes : no
      end
    end

    attr_reader :member, :attendance

    def initialize(member, attendance:)
      @member = member
      @attendance = attendance
    end

    def summaries
      return [] unless attendance

      Member.where(id: CouncilServicePeriod.select(:member_id)).where.not(id: member.id).order(:name).filter_map do |peer|
        result = compare(peer)
        result if result.fetch(:overlapping_service)
      end
    end

    # Pick examples with repeated agreement or disagreement. Keep the actual
    # shared denominator visible because colleagues may serve different terms.
    def peer_examples(comparisons)
      %i[same different].filter_map do |kind|
        samples = comparisons.filter_map do |comparison|
          total = comparison.fetch(:divided_compared)
          same = comparison.fetch(:divided_same)
          count = kind == :same ? same : total - same
          next unless count >= 2 && count * 2 > total

          { peer: comparison.fetch(:peer), count:, total:, kind: }
        end
        samples.max_by { |sample| [ sample[:count], -sample[:total] ] }
      end
    end

    def splits
      @splits ||= motions.filter_map do |motion|
        ballots = recorded_ballots(motion)
        own = ballots.find { |vote| vote.member_id == member.id }&.value
        next unless own.in?(%w[yes no]) && OfficialProfile.substantive_description?(motion.description)

        yes = ballots.select { |vote| vote.value == "yes" }
        no = ballots.select { |vote| vote.value == "no" }
        next if yes.empty? || no.empty?

        missing = [ COUNCIL_SEATS - ballots.size, 0 ].max
        side = if (yes.size - no.size).abs <= missing
          :undetermined
        elsif (own == "yes") == (yes.size > no.size)
          :majority
        else
          :minority
        end
        topic = motion.agenda_item&.agenda_item_topics.to_a.map(&:topic).select(&:approved?)
          .max_by { |item| [ item.resident_impact_score.to_i, -item.id ] }
        Split.new(motion:, own:, yes:, no:, side:, topic:)
      end
    end

    def issue_groups
      splits.group_by { |split| split.topic || split.motion.agenda_item || split.motion }.values.sort_by do |group|
        first = group.first
        [ group.any? { |split| split.side == :minority } ? 0 : 1, -first.topic&.resident_impact_score.to_i,
          -first.motion.meeting.starts_at.to_i, -first.motion.id ]
      end
    end

    def compare(peer)
      periods = CouncilPeriod.new(peer).selectable
      profile = OfficialProfile.new(member)
      rows = motions.map do |motion|
        date = motion.meeting.starts_at.to_date
        eligible = periods.any? { |period| period.started_on <= date && (period.ended_on.nil? || period.ended_on >= date) }
        ballots = motion.votes.index_by(&:member_id)
        own = ballots[member.id]&.value
        other = ballots[peer.id]&.value
        excluded = if !profile.substantive_motion?(motion)
          "Routine procedural motion"
        elsif !eligible
          "Outside documented shared service"
        elsif !own.in?(%w[yes no]) || !other.in?(%w[yes no])
          "Missing yes/no vote"
        elsif [ ballots[member.id], ballots[peer.id] ].any? { |vote| vote.evidence_basis == "attendance_derived" }
          "Vote inferred from attendance"
        end
        counts = recorded_counts(motion)
        { motion: motion, own: own, other: other, excluded: excluded,
          yes: counts.fetch("yes", 0), no: counts.fetch("no", 0),
          same: excluded.nil? && own == other, divided: counts.key?("yes") && counts.key?("no") }
      end
      included = rows.select { |row| row.fetch(:excluded).nil? }
      divided = included.select { |row| row.fetch(:divided) }
      selected = attendance&.fetch(:period)
      overlapping = selected && periods.any? do |period|
        period.started_on <= (selected.ended_on || Date.current) &&
          (period.ended_on || Date.current) >= selected.started_on
      end
      { peer: peer, rows: rows, same: included.count { |row| row.fetch(:same) }, compared: included.size,
        divided_same: divided.count { |row| row.fetch(:same) }, divided_compared: divided.size,
        overlapping_service: !!overlapping, duplicate_meetings: duplicate_meetings }
    end

    private

    def recorded_ballots(motion)
      @recorded_ballots ||= {}
      @recorded_ballots[motion.id] ||= motion.votes.reject { |vote| vote.evidence_basis == "attendance_derived" }
    end

    def recorded_counts(motion)
      @recorded_counts ||= {}
      @recorded_counts[motion.id] ||= recorded_ballots(motion).map(&:value).tally
    end

    def source_motions
      @source_motions ||= Motion.where(meeting_id: attendance&.fetch(:meeting_ids) || [])
        .where(acting_committee_id: [ nil, attendance&.fetch(:committee_id) ])
        .joins(:meeting).preload(:meeting, { agenda_item: { agenda_item_topics: :topic } }, votes: :member)
        .order("meetings.starts_at DESC", id: :desc).to_a
    end

    def duplicate_meetings
      @duplicate_meetings ||= begin
        vote_bearing_ids = source_motions.select { |motion| motion.votes.any? }.map(&:meeting_id).uniq
        (attendance&.fetch(:rows) || []).select { |row| (row.fetch(:meeting_ids) & vote_bearing_ids).size > 1 }
      end
    end

    def motions
      @motions ||= begin
        ambiguous_ids = duplicate_meetings.flat_map { |row| row.fetch(:meeting_ids) }
        source_motions.reject { |motion| ambiguous_ids.include?(motion.meeting_id) }
      end
    end
  end
end
