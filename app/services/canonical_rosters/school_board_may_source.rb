module CanonicalRosters
  class SchoolBoardMaySource < Parser
    HOST = "https://trschools-k12-wi.community.diligentoneplatform.com".freeze
    MEETINGS_URL = "#{HOST}/Services/MeetingsService.svc/meetings".freeze
    DOCUMENT_PREFIX = "#{HOST}/document/".freeze

    # Diligent public HTML document types in order of authority.
    DOCUMENT_TYPES = [ 55, 9, 1 ].freeze
    FULL_NAME = /\A\p{L}[\p{L}.'’-]*(?:\s+\p{L}[\p{L}.'’-]*)+\z/

    attr_reader :meeting_on

    def initialize(day:, fetcher: HttpFetcher.new)
      @day = day
      @fetcher = fetcher
    end

    def call
      may_meetings.each do |id, date|
        documents = meeting_documents(id, date)
        DOCUMENT_TYPES.each do |type|
          documents.select { |document| document["DocumentType"] == type }.each do |document|
            snapshot = full_roll_call(document)
            if snapshot
              @meeting_on = date
              return snapshot
            end
          end
        end
      end

      raise Error, "No complete May School Board roll call found in published agendas or minutes"
    end

    private

    def may_meetings
      meetings = JSON.parse(@fetcher.call("#{MEETINGS_URL}?month=5&year=#{@day.year}&surroundingmonths=1"))
      raise Error, "School Board May calendar could not be read" unless meetings.is_a?(Array)

      meetings.grep(Hash).filter_map do |meeting|
        id = meeting["Id"]
        next unless id.is_a?(Integer) && id.positive? && meeting["Published"] == true
        next unless meeting["Name"].to_s.match?(/\ARegular Board Meeting\b/i)

        date = Date.iso8601(meeting["MeetingDate"].to_s)
        [ id, date ] if date.between?(Date.new(@day.year, 5, 1), @day)
      end.uniq.sort_by { |_, date| date }.reverse
    rescue JSON::ParserError, Date::Error
      raise Error, "School Board May calendar could not be read"
    end

    def meeting_documents(id, date)
      data = JSON.parse(@fetcher.call("#{MEETINGS_URL}/#{id}/meetingDocuments"))
      unless data.is_a?(Hash) && data["Documents"].is_a?(Array) && Date.parse(data["MeetingDateFormatted"].to_s) == date
        raise Error, "School Board publication could not be read for #{date}"
      end

      data.fetch("Documents").grep(Hash)
    rescue JSON::ParserError, Date::Error
      raise Error, "School Board publication could not be read for #{date}"
    end

    def full_roll_call(document)
      return unless document["Id"].is_a?(Integer) && document["Id"].positive? && document["Html"].is_a?(String)

      paragraphs = Nokogiri::HTML(document["Html"]).css("p")
      candidates = paragraphs.filter_map { |paragraph| roll_call_names(paragraph.text.squish) }
      return unless candidates.one?

      names = candidates.first
      return unless names.size == 7 && names.map(&:downcase).uniq.size == 7
      return unless names.all? { |name| FULL_NAME.match?(name) && !name.match?(/\b(?:present|absent|excused|vacant|vacancy)\b/i) }

      entries = names.map { |name| entry(name: name, membership_role: "member", membership_title: "Commissioner") }
      Snapshot.new(key: "school_board_may", committee_name: SchoolBoardSource::BODY,
        membership_source: "organization_roster", position_source: nil,
        source_url: "#{DOCUMENT_PREFIX}#{document['Id']}/", managed_roles: SchoolBoardSource::ROLES.values.uniq,
        entries: entries)
    end

    def roll_call_names(text)
      names = text[/\broll call:\s*(?:commissioners|board members)\s*:?\s+(.+)\z/i, 1]
      names ||= text[/\A(?:[A-Z]\.\s*)?(?:board members\s+)?present:\s*(.+)\z/i, 1]
      return unless names

      names.gsub(/\s*\([^()]*\)/, "").gsub(/\.\s*(?:excused|absent):\s*/i, ", ")
        .delete_suffix(".").split(/\s*,\s*(?:and\s+)?|\s+and\s+/i)
    end
  end
end
