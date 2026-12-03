module DevelopmentBoards
  # A date or topic alone cannot establish which board acted. Read the body's
  # section or motion label; clear that context at shared meeting business.
  class Minutes
    SECTION = /\b(?:(BIDC|CDA)\s+(?:business|action items?|discussion items?)\b|(?:BIDC|CDA)\s*(?:and|\/|&)\s*(?:BIDC|CDA)\s+(?:business|action|informational)|(?:(?:information|discussion) only|closed (?:executive )?session|reconvene in open session|adjournment|next regularly scheduled meeting)\b)/i
    ROLL_LABEL = /\b(?:(BIDC|CDA)\s+members?\b\s*(present|absent(?: and excused)?|excused)?|\b(absent(?: and excused)?|excused)\s*:)/i

    def initialize(text)
      @text = text.to_s.squish
      @search = @text.downcase.tr("’", "'")
    end

    def self.heading(title)
      title = title.to_s.strip.sub(/\A(?:\d+|[A-Z])[.)]\s*/i, "")
      return if title.match?(/\b(?:BIDC|CDA)\s*(?:and|\/|&)\s*(?:BIDC|CDA)\b/i)
      match = title.match(/\A(BIDC|CDA)\s+(?:business|action|discussion|information|consideration)\b|\Aapproval by (BIDC|CDA)\b|possible action by (?:the )?(community development authority|business and industrial development committee)\b/i)
      name = match&.captures&.compact&.first
      return unless name
      name.match?(DevelopmentBoards::CDA) ? "CDA" : "BIDC"
    end

    def roll_calls
      @roll_calls ||= begin
        roll = (@text.split(/roll call\b/i, 2)[1] || @text).gsub(/members(?=present|absent)/i, "Members ")
        roll = roll.split(/\b(?:others present|also present|invited guests|public input|approval of (?:the )?minutes|3\.\s+[A-Z])/i, 2).first.to_s
        labels = roll.to_enum(:scan, ROLL_LABEL).map { Regexp.last_match }
        board = nil
        labels.each_with_index.filter_map do |label, i|
          board = label[1].upcase if label[1]
          next unless board
          # A single unqualified "Absent:" after both rolls may cover either board.
          if label[3] && labels.first(i).filter_map { |prior| prior[1]&.upcase }.uniq.many?
            next unless labels.first(i).any? { |prior| (prior[2] || prior[3]).to_s.match?(/absent|excused/i) }
          end
          status = (label[2] || label[3]).to_s.downcase
          status = status.include?("excused") ? "excused" : (status == "absent" ? "absent" : "present")
          names = roll[label.end(0)...(labels[i + 1]&.begin(0) || roll.size)]
            .sub(/\b(?:it was noted|(?:Mr\. \w+|the chair) (?:noted|stated)|one vacancy)\b.*/i, "")
          [ board, status, names ]
        end
      end
    end

    def attendance(person, aliases)
      result = {}
      names = [ person, *aliases ].select { |name| name.split.size >= 2 }
      roll_calls.each do |board, status, list|
        if names.any? { |name| list.match?(/\b#{Regexp.escape(name)}\b/i) }
          result[board] = status
        end
      end
      result
    end

    def motion_context(motion)
      return [ nil, nil ] if @text.blank?
      description = motion.description.to_s
      excerpt = motion.decision_observation&.location_check&.fetch("excerpt", nil)
      start = unique_offset(excerpt) if excerpt.present?
      located = start && @text[start, excerpt.squish.length]
      unless start
        words = description.downcase.tr("’", "'").sub(/\Amotion (?:made )?(?:to |that )?/i, "").split
        return [ nil, nil ] if words.size < 4
        words.each_cons([ words.size, 8 ].min) do |window|
          start = unique_offset(window.join(" "))
          break if start
        end
      end
      return [ nil, nil ] unless start

      before = @text[0...start]
      section = before.to_enum(:scan, SECTION).map { Regexp.last_match[1]&.upcase }.last
      # Some observations start at the verb, others start at the board label.
      lead = before.last(200).split(/[.!?]\s+/, -1).last.to_s
      sentence = (lead + (located || @text[start, 350])).split(/[.!?]\s+/).first.to_s
      action = located || sentence
      return [ :shared, nil ] if action.match?(/\A(?:for |by )?(?:the )?(?:CDA|BIDC) (?:and|&) (?:the )?(?:CDA|BIDC)\b/i) ||
        action.scan(/\b(BIDC|CDA):/i).flatten.map(&:upcase).uniq.many?
      label = action[/\A\s*(BIDC|CDA):/i, 1] || action[/\b(BIDC|CDA):\s*(?:a )?motion/i, 1] ||
        action[/\bfor (?:the )?(BIDC|CDA)\s*(?:,| to\b)/i, 1] ||
        action[/\b(?:vote of (?:the )?|approval by |adjourn the )(BIDC|CDA)\b/i, 1] ||
        action[/\b(BIDC|CDA):\s*Ayes:/i, 1] ||
        sentence[/\bfor (?:the )?(BIDC|CDA),/i, 1]
      mover = action[/\b(?:motion (?:was )?(?:made )?by|made by) ([\p{L}'’-]+(?: [\p{L}'’-]+)?)(?=,| to | seconded)/i, 1] ||
        action[/\b([\p{L}'’-]+) (?:moved|made a motion)\b/i, 1]
      [ label&.upcase || section, mover ]
    end

    private

    def unique_offset(phrase)
      needle = phrase.to_s.downcase.tr("’", "'").squish
      return if needle.blank?
      start = @search.index(needle)
      start if start && !@search.index(needle, start + 1)
    end
  end
end
