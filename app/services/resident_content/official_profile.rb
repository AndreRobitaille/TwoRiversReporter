module ResidentContent
  class OfficialProfile
    PROCEDURAL_PATTERNS = [
      /adjourn/i,
      /(?:approv(?:e|al)|accept).*minutes/i,
      /(?:approv|accept|adopt).*consent\s+agenda/i,
      /approve.*agenda\s+as/i,
      /close.*public\s+hearing/i,
      /open.*public\s+hearing/i,
      /\b(?:enter|convene|move|go)\b.*closed\s+session/i,
      /\b(?:allow|approve)\s+council\s*members?\b.*\bparticipate\b.*remote\s+location/i,
      /reconvene|go into open session/i,
      /roll\s+call/i,
      /pledge\s+of\s+allegiance/i
    ].freeze

    def initialize(member, council_meeting_ids: nil, during: nil, committee: nil)
      @member = member
      @council_meeting_ids = council_meeting_ids
      @during = during
      @committee = committee
    end

    def votes
      records = @member.votes.joins(motion: :meeting)
        .includes(motion: [ :meeting, :votes, :acting_committee, { agenda_item: [ :parent, { agenda_item_topics: :topic } ] } ])
        .order("meetings.starts_at DESC", id: :desc)
      records = records.where(motion_id: DevelopmentBoards.for_board(Motion.all, @committee).select(:id)) if @committee
      records = records.where(motions: { meeting_id: @council_meeting_ids }) unless @council_meeting_ids.nil?
      records
    end

    def proposed_board_motions
      records = Motion.where(moved_by_id: @member.id).where.not(acting_committee_id: nil)
      records = DevelopmentBoards.for_board(records, @committee) if @committee
      records = records.where(meeting_id: @council_meeting_ids) if @council_meeting_ids
      records.includes(:meeting, :acting_committee, { agenda_item: { agenda_item_topics: :topic } }).select { |motion| substantive_motion?(motion) }
    end

    def vote_groups(records = resident_votes)
      build_vote_groups(records)
    end

    def resident_votes
      votes.select { |vote| featured_vote?(vote) }
    end

    def vote_highlights
      decisions = votes.where(value: %w[yes no abstain], motions: { outcome: %w[passed failed] }).select do |vote|
        substantive_motion?(vote.motion)
      end
      groups, other = vote_groups(decisions)
      ranked = groups.map { |group| [ group.fetch(:votes).first, group.fetch(:topic) ] }
      (ranked + other.map { |vote| [ vote, nil ] }).first(3)
    end

    def featured_vote?(vote)
      !(procedural_vote?(vote) && unanimously_approved?(vote.motion))
    end

    def substantive_motion?(motion)
      self.class.substantive_description?(motion.description)
    end

    def self.substantive_description?(description)
      description.present? && PROCEDURAL_PATTERNS.none? { |pattern| description.match?(pattern) }
    end

    def attendance
      recorded_attendance&.map do |committee, details|
        counts = details.fetch(:counts)
        total = counts.values.sum
        present = counts.fetch("present")
        records = DevelopmentBoards.attendance_for(MeetingAttendance.voting_members, committee)
        code = DevelopmentBoards::NAMES.key(committee.name)
        present_rate = Arel.sql(<<~SQL.squish, code)
          ROUND(100.0 * COUNT(*) FILTER (
            WHERE COALESCE(board_statuses ->> CAST(? AS text), meeting_attendances.status) = 'present'
          ) / COUNT(*))
        SQL
        peers = records.joins(:meeting).where("meetings.starts_at <= ?", Time.current).where.not(member_id: @member.id)
          .group(:member_id).having("COUNT(*) >= 3").pluck(present_rate)
        average = (peers.sum / peers.size).round if peers.any?
        [ committee, { total: total, present: present, pct: (100.0 * present / total).round, avg_rate: average } ]
      end
    end

    # Recorded rows only; these are not complete-term denominators or comparable
    # peer rates. The separate Council projection reconciles its known inventory.
    def recorded_attendance(excluding_committee_id: nil)
      records = @member.meeting_attendances.voting_members.joins(:meeting)
        .where("meetings.starts_at <= ?", Time.current).includes(meeting: :committee)
      records = records.where(meetings: { starts_at: @during }) if @during
      records = records.where.not(meetings: { committee_id: excluding_committee_id }) if excluding_committee_id
      groups = Hash.new { |hash, committee| hash[committee] = [] }
      boards = {}
      records.each do |record|
        meeting = record.meeting
        next if meeting.cancelled?
        if DevelopmentBoards.joint?(meeting.body_name)
          record.board_statuses.each do |code, status|
            board = boards[code] ||= Committee.find_by(name: DevelopmentBoards::NAMES.fetch(code))
            groups[board] << [ meeting, status ] if board
          end
        elsif meeting.committee
          groups[meeting.committee] << [ meeting, record.status ]
        end
      end
      result = groups.map do |committee, attendances|
        statuses = attendances.group_by { |meeting, _status| meeting.duplicate_identity_key }.values.map do |duplicates|
          values = duplicates.map(&:last).uniq
          values.one? ? values.sole : "unknown"
        end
        counts = CouncilAttendance::LABELS.keys.to_h { |status| [ status, statuses.count(status) ] }
        dates = attendances.map { |meeting, _status| meeting.starts_at.to_date }.minmax
        [ committee, { counts: counts, dates: dates } ]
      end
      result.sort_by! { |committee, _| [ committee.name == "City Council" ? 0 : 1, committee.name ] }
      result.presence
    end

    private

    def unanimously_approved?(motion)
      attending_votes = motion.votes.reject { |vote| vote.value == "absent" }
      motion.outcome == "passed" && attending_votes.any? && attending_votes.all? { |vote| vote.value == "yes" }
    end

    def build_vote_groups(votes)
      topic_votes = Hash.new { |h, k| h[k] = { topic: nil, votes: [], latest_date: nil, qualifies: false } }

      votes.each do |vote|
        topics = vote.motion.agenda_item&.agenda_item_topics&.map(&:topic)&.select { |t| t.status == "approved" }

        next if topics.blank?

        topics.each do |topic|
          group = topic_votes[topic.id]
          group[:topic] = topic
          group[:votes] << vote
          meeting_date = vote.motion.meeting.starts_at
          group[:latest_date] = meeting_date if group[:latest_date].nil? || meeting_date > group[:latest_date]

          if topic.resident_impact_score && topic.resident_impact_score >= 3
            group[:qualifies] = true
          end

          unless group[:qualifies]
            vote_counts = vote.motion.votes.each_with_object(Hash.new(0)) { |v, h| h[v.value] += 1 }
            majority_value = vote_counts.max_by { |_, count| count }&.first
            total = vote_counts.values.sum
            majority_count = vote_counts[majority_value] || 0
            if majority_value && vote.value != majority_value && majority_count < total
              group[:qualifies] = true
            end
          end
        end
      end

      # Sort by impact score then recency
      qualified = topic_votes.values
        .select { |g| g[:qualifies] }
        .sort_by { |g| [ -(g[:topic].resident_impact_score || 0), g[:latest_date] ? -g[:latest_date].to_i : 0, g[:topic].id ] }
        .first(5)

      # Display a decision once, under its highest-ranked featured topic.
      displayed_vote_ids = Set.new
      qualified.each do |group|
        group[:votes].select! { |vote| displayed_vote_ids.add?(vote.id) }
      end
      qualified.reject! { |group| group[:votes].empty? }

      other_votes = votes.reject { |vote| displayed_vote_ids.include?(vote.id) }
      [ qualified, other_votes ]
    end

    def procedural_vote?(vote)
      !substantive_motion?(vote.motion)
    end
  end
end
