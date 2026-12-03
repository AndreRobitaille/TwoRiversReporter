module ResidentContent
  class RecordTopics
    Entry = Data.define(:action, :vote, :motion) do
      def meeting
        action ? action.fetch(:meeting) : motion.meeting
      end

      def date
        action ? Date.iso8601(action.dig(:evidence, "occurred_on")) : meeting.starts_at.to_date
      end
    end

    Group = Data.define(:key, :topic, :entries) do
      def example
        entries.find(&:action) || entries.find { |entry| entry.motion.outcome.in?(%w[passed failed]) } || entries.first
      end
    end

    def initialize(profile, actions:)
      @profile, @actions = profile, actions
    end

    def featured
      initiative = groups.find { |group| group.example.action }
      return groups.first(3) unless initiative

      [ initiative, *(groups - [ initiative ]).first(2) ]
    end

    def more
      groups.select(&:topic) - featured
    end

    def search(query)
      words = query.downcase.split
      groups.select do |group|
        next false unless group.topic

        name = group.topic.canonical_name.downcase
        group.entries.any? do |entry|
          text = if entry.action
            entry.action.dig(:evidence, "quote")
          else
            entry.motion.description
          end
          searchable = "#{name} #{text.to_s.downcase}"
          words.all? { |word| searchable.include?(word) }
        end
      end
    end

    def groups
      @groups ||= begin
        entries = @actions.map { |action| Entry.new(action: action, vote: nil, motion: nil) }
        entries.concat(@profile.resident_votes.filter_map do |vote|
          Entry.new(action: nil, vote: vote, motion: vote.motion) if vote.value.in?(%w[yes no abstain recused])
        end)

        voted = entries.filter_map { |entry| entry.motion&.id }.to_set
        @profile.proposed_board_motions.each do |motion|
          entries << Entry.new(action: nil, vote: nil, motion: motion) unless voted.include?(motion.id)
        end

        entries.group_by { |entry| topic_key(entry) }.map do |(key, topic), items|
          ordered = items.sort_by { |entry| [ entry.date, entry.meeting.id, entry.action ? 1 : 0 ] }.reverse
          Group.new(key: key, topic: topic, entries: ordered)
        end.sort_by do |group|
          [ -group.topic&.resident_impact_score.to_i, -group.entries.first.date.jd, group.key ]
        end
      end
    end

    private

    def topic_key(entry)
      topics = if entry.action
        entry.action.fetch(:topics)
      else
        entry.motion.agenda_item&.agenda_item_topics.to_a.map(&:topic).select(&:approved?)
      end
      topic = topics.max_by { |item| [ item.resident_impact_score.to_i, -item.id ] }
      return [ "topic-#{topic.id}", topic ] if topic

      motion = entry.motion
      [ motion.agenda_item_id ? "item-#{motion.agenda_item_id}" : "motion-#{motion.id}", nil ]
    end
  end
end
