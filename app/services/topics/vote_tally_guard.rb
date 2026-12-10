module Topics
  class VoteTallyGuard
    CANONICAL_ROSTER_SOURCES = %w[official_roster organization_roster].freeze
    KNOWN_SEAT_CAPS = {
      CanonicalRosters::CityCouncilSource::COMMITTEE => CanonicalRosters::CityCouncilSource::SEATS,
      CanonicalRosters::SchoolBoardSource::BODY => CanonicalRosters::SchoolBoardSource::SEATS
    }.freeze
    PROSE_KEYS = %w[headline upcoming_headline].freeze
    EDITORIAL_KEYS = %w[current_state what_to_watch process_concerns].freeze
    RENDERED_KEYS = %w[editorial_content record_content].freeze
    TALLY = /(?<!\d)(\d{1,2})(?:\s*[\-\u2013\u2014]\s*|\s+to\s+)(\d{1,2})(?!\d)/
    VOTE_BEFORE = /\b(?:vot(?:e|ed|es|ing)|approv(?:e|ed|es|al|ing)|pass(?:ed|es|ing)?|fail(?:ed|s|ing)?|unanimous(?:ly)?)\b,?(?:\s+\S+){0,4}\s*\z/i
    VOTE_AFTER = /\A\s*(?:\S+\s+){0,4}\b(?:votes?|voting|approvals?|unanimous(?:ly)?|approving)\b/i
    MONTH_BEFORE = /\b(?:Jan(?:uary)?|Feb(?:ruary)?|Mar(?:ch)?|Apr(?:il)?|May|Jun(?:e)?|Jul(?:y)?|Aug(?:ust)?|Sep(?:t(?:ember)?)?|Oct(?:ober)?|Nov(?:ember)?|Dec(?:ember)?)\.?\s*\z/i
    PAGE_BEFORE = /\b(?:pages?|pp?)\.?\s*\z/i
    RATIO_AFTER = /\A\s*ratio\b/i
    UNIT_AFTER = /\A(?:\s*-\s*|\s+)(?:square\s+)?(?:feet|foot|ft|inches|inch|miles|mile|percent|years|year|months|month|days|day|hours|hour|minutes|minute|dollars|dollar|acres|acre)\b|\A\s*%/i
    ABBREVIATION_BEFORE = /\b(?:Jan|Feb|Mar|Apr|Jun|Jul|Aug|Sep|Sept|Oct|Nov|Dec|Mr|Mrs|Ms|Dr|St|pp|p)\.$/i

    Removal = Struct.new(:tally, :sum, :limit, keyword_init: true)
    Body = Struct.new(:name, :limit, :pattern, keyword_init: true)

    attr_reader :removals

    def self.for(topic:, meeting:)
      bodies = bodies_for(topic, meeting)
      limits = bodies.map(&:limit)
      default_limit = limits.any? && limits.all? ? limits.max : nil
      new(bodies: bodies, default_limit: default_limit)
    end

    def initialize(bodies:, default_limit:)
      @bodies = bodies
      @default_limit = default_limit
      @removals = []
    end

    def sanitize(text)
      return text unless text.is_a?(String) && text.match?(TALLY)

      result = text.dup
      matches = text.to_enum(:scan, TALLY).map { Regexp.last_match }
      removed = false
      matches.reverse_each do |match|
        next unless strip_match?(text, match)

        from, to = removal_span(text, match)
        result[from...to] = ""
        @removals << Removal.new(tally: match[0], sum: tally_sum(match), limit: limit_at(text, match.begin(0)))
        removed = true
      end
      removed ? cleanup(result) : text
    end

    def sanitize_analysis(analysis)
      return analysis unless analysis.is_a?(Hash)

      data = analysis.deep_dup
      PROSE_KEYS.each { |key| replace_prose(data, key) }
      editorial = data["editorial_analysis"]
      EDITORIAL_KEYS.each { |key| replace_prose(editorial, key) } if editorial.is_a?(Hash)
      Array(data["factual_record"]).each do |entry|
        replace_prose(entry, "event") if entry.is_a?(Hash)
      end
      data
    end

    def sanitize_rendered(rendered)
      return rendered unless rendered.is_a?(Hash)

      rendered.each_with_object({}) do |(key, value), copy|
        copy[key] = RENDERED_KEYS.include?(key.to_s) ? sanitize_prose(value) : value
      end
    end

    def log!(topic_id:, logger: Rails.logger)
      removals.each do |removal|
        logger.info("VoteTallyGuard stripped #{removal.tally.inspect} (#{removal.sum} exceeds #{removal.limit} seated) topic_id=#{topic_id}")
      end
    end

    def self.bodies_for(topic, meeting)
      ids = topic.topic_appearances.select(:meeting_id)
      meetings = Meeting.where(id: ids).includes(:committee).to_a
      meetings << meeting if meeting && meetings.none? { |row| row.id == meeting.id }
      meetings.filter_map { |row| body_for(row) }.uniq { |body| body.name.to_s.downcase }
    end
    private_class_method :bodies_for

    def self.body_for(meeting)
      committee = meeting.committee || Committee.resolve(meeting.body_name)
      if committee
        names = [ committee.name, *CommitteeAlias.where(committee_id: committee.id).pluck(:name) ]
        Body.new(name: committee.name, limit: ceiling_for(committee), pattern: pattern_for(names))
      elsif meeting.body_name.present?
        name = meeting.body_name.strip
        Body.new(name: name, limit: KNOWN_SEAT_CAPS[name], pattern: pattern_for([ name ]))
      end
    end
    private_class_method :body_for

    def self.ceiling_for(committee)
      return KNOWN_SEAT_CAPS[committee.name] if KNOWN_SEAT_CAPS.key?(committee.name)

      roster = committee.committee_memberships.on_roster
      return nil unless roster.where(source: CANONICAL_ROSTER_SOURCES).exists?

      roster.where(source: CANONICAL_ROSTER_SOURCES + %w[admin_manual]).distinct.count(:member_id)
    end
    private_class_method :ceiling_for

    def self.pattern_for(names)
      labels = names.compact.map { |name| name.to_s.strip }.reject(&:empty?).uniq
      labels << "Council" if labels.any? { |name| name.casecmp("City Council").zero? }
      alternates = labels.sort_by { |label| -label.length }.map { |label| Regexp.escape(label) }
      return if alternates.empty?

      /(?<![[:alnum:]])(?:#{alternates.join("|")})(?![[:alnum:]])/i
    end
    private_class_method :pattern_for

    private

    def replace_prose(hash, key)
      return unless hash.is_a?(Hash) && hash.key?(key)

      hash[key] = sanitize_prose(hash[key])
    end

    def sanitize_prose(value)
      case value
      when String then sanitize(value)
      when Array then value.map { |item| item.is_a?(String) ? sanitize(item) : item }
      else value
      end
    end

    def strip_match?(text, match)
      return false if ignored_number?(text, match)
      return false unless vote_context?(text, match)

      limit = limit_at(text, match.begin(0))
      limit.present? && tally_sum(match) > limit
    end

    def ignored_number?(text, match)
      before = text[[ match.begin(0) - 24, 0 ].max...match.begin(0)].to_s
      after = text[match.end(0), 16].to_s
      return true if match.begin(0).positive? && text[match.begin(0) - 1] == "$"

      before.match?(MONTH_BEFORE) || before.match?(PAGE_BEFORE) || after.match?(RATIO_AFTER) || after.match?(UNIT_AFTER)
    end

    def vote_context?(text, match)
      before = text[[ match.begin(0) - 80, 0 ].max...match.begin(0)].to_s
      after = text[match.end(0), 80].to_s
      before.match?(VOTE_BEFORE) || after.match?(VOTE_AFTER)
    end

    def limit_at(text, index)
      start_at, finish_at = sentence_span(text, index)
      sentence = text[start_at...finish_at]
      named = @bodies.select { |body| body.pattern && sentence.match?(body.pattern) }
      return nil if named.many?

      named.one? ? named.first.limit : @default_limit
    end

    def sentence_span(text, index)
      start_at = 0
      (index - 1).downto(0) do |cursor|
        if sentence_boundary?(text, cursor)
          start_at = cursor + 1
          break
        end
      end
      finish_at = text.length
      (index...text.length).each do |cursor|
        if sentence_boundary?(text, cursor)
          finish_at = cursor + 1
          break
        end
      end
      [ start_at, finish_at ]
    end

    def sentence_boundary?(text, index)
      return true if text[index] == "\n"
      return false unless text[index].match?(/[.!?]/)

      nxt = text[index + 1]
      return false unless nxt.nil? || nxt.match?(/\s/)

      !text[[ index - 8, 0 ].max..index].match?(ABBREVIATION_BEFORE)
    end

    def tally_sum(match)
      match[1].to_i + match[2].to_i
    end

    def removal_span(text, match)
      from = match.begin(0)
      to = match.end(0)
      if from.positive? && text[from - 1] == " "
        from -= 1
      elsif to < text.length && text[to] == " "
        to += 1
      end
      [ from, to ]
    end

    def cleanup(text)
      text.gsub(/[^\S\n]{2,}/, " ").gsub(/[^\S\n]+([.,;:!?])/, "\\1")
    end
  end
end
