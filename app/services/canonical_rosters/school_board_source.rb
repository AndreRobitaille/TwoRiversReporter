module CanonicalRosters
  class SchoolBoardSource < Parser
    URL = "https://trschools-k12-wi.community.diligentoneplatform.com/portal/".freeze
    BODY = "Two Rivers School Board".freeze
    SEATS = 7
    ROLES = {
      "President" => "chair",
      "Vice President" => "vice_chair",
      "Treasurer" => "member",
      "Clerk" => "secretary",
      "Commissioner" => "member"
    }.freeze

    def initialize(fetcher: HttpFetcher.new)
      @fetcher = fetcher
    end

    def call
      document = Nokogiri::HTML(@fetcher.call(URL))
      welcome = document.at_css("#item-title-119")&.ancestors(".tile")&.first
      entries = Array(welcome&.css("p:has(a[href^='mailto:'])")).filter_map do |row|
        name, title = row.text.split(row.at_css("a").text, 2).first.squish.split(/\s+[-–—]\s+/, 2)
        title = title.sub("Commisioner", "Commissioner") if title
        role = ROLES[title]
        next unless name.present? && role

        entry(name: name, membership_role: role, membership_title: title)
      end
      validate_unique_entries!(entries, expected: SEATS)
      unless entries.map(&:membership_title).tally == ROLES.keys.index_with { |title| title == "Commissioner" ? 3 : 1 }
        raise Error, "#{BODY} officer and commissioner seats could not be verified"
      end

      Snapshot.new(key: "school_board", committee_name: BODY,
        membership_source: "organization_roster", position_source: nil, source_url: URL,
        managed_roles: ROLES.values.uniq, entries: entries)
    end
  end
end
