module ResidentContent
  class CivicConnections
    Connection = Data.define(:member, :kind, :roles, :sources, :context)
    Role = Data.define(:phrase, :source_label, :source_url, :date)
    COMMITTEE_NAMES = [ "Two Rivers School Board", "Committee on Aging" ].freeze
    VERIFIED_SOURCES = %w[official_roster organization_roster admin_manual].freeze

    def initialize(member)
      @member = member
    end

    def call
      relationships = CivicRelationship.published.for_member(@member).includes(:first_member, :second_member)
      peers = relationships.map { |relationship| relationship.other_member(@member) }
      return [] if peers.empty?

      public_ids = ElectionPublication.current.public_members.where(id: peers.map(&:id)).ids.to_set
      relationships.zip(peers).filter_map do |relationship, peer|
        next unless public_ids.include?(peer.id)

        roles = [ council_role(peer), *committee_roles(peer) ].compact
        Connection.new(member: peer, kind: relationship.kind, roles: roles,
          sources: relationship.sources, context: relationship.context)
      end.sort_by { |connection| connection.member.name }
    end

    private

    def council_role(member)
      body = "City Council"
      minutes = Minutes::VotingRecord.latest_for(member, body)
      minutes_date = minutes&.meeting&.starts_at&.to_date
      period = member.council_service_periods.where(started_on: ..Date.current).newest_first.first
      if period&.ended_on && period.ended_on <= Date.current && (minutes_date.nil? || period.ended_on >= minutes_date)
        return period_role(period, "is a former City Council member", boundary: :end)
      end

      last_service = [ minutes_date, period&.started_on ].compact.max
      if last_service
        turnover = Minutes::VotingRecord.council_turnover_after(last_service)
        return minutes_role(turnover, body, "is a former City Council member") if turnover
        return minutes_role(minutes, body, "serves on the City Council") if minutes_date == last_service

        return period_role(period, "serves on the City Council", boundary: :start)
      end

      position = member.member_positions.where(kind: "city_council")
        .where("started_on IS NULL OR started_on <= ?", Date.current)
        .order(Arel.sql("ended_on DESC NULLS FIRST"), :id).first
      return unless position

      phrase = position.ended_on && position.ended_on <= Date.current ?
        "is a former City Council member" : "serves on the City Council"
      Role.new(phrase: phrase, source_label: "City Council service record", source_url: position.source_url,
        date: position.ended_on || position.verified_at.to_date)
    end

    def committee_roles(member)
      rows = member.committee_memberships.joins(:committee).includes(:committee)
        .where(committees: { name: COMMITTEE_NAMES }, source: VERIFIED_SOURCES)
        .where(role: %w[chair vice_chair member secretary])
        .where("started_on IS NULL OR started_on <= ?", Date.current)
        .order(Arel.sql("ended_on DESC NULLS FIRST"), :id)

      latest = rows.to_a.uniq(&:committee_id).index_by { |membership| membership.committee.name }
      COMMITTEE_NAMES.filter_map do |body|
        committee_role(member, body, latest[body])
      end
    end

    def committee_role(member, body, membership)
      school_board = body == CanonicalRosters::SchoolBoardSource::BODY
      return unless school_board || membership

      minutes = Minutes::VotingRecord.latest_for(member, body)
      minutes_date = minutes&.meeting&.starts_at&.to_date
      if school_board && minutes_date && preceding_board_cycle?(membership, minutes_date)
        minutes = nil
      end
      title = membership&.position_title
      current_phrase = case title
      when "City Council Representative" then "represents the City Council on the #{body}"
      when "Citizen Member" then "holds a citizen seat on the #{body}"
      else "serves on the #{body}"
      end
      ended_on = membership&.ended_on
      if ended_on && ended_on <= Date.current &&
          (minutes.nil? || (membership.source == "admin_manual" && ended_on >= minutes_date))
        return membership_role(membership, body, "formerly served on the #{body}")
      end

      return minutes_role(minutes, body, current_phrase) if minutes
      membership_role(membership, body, current_phrase) if membership
    end

    def preceding_board_cycle?(membership, minutes_date)
      return false unless membership&.verified_at

      source = membership.end_source_url.presence || membership.source_url
      source.to_s.start_with?(CanonicalRosters::SchoolBoardMaySource::DOCUMENT_PREFIX) &&
        minutes_date < membership.verified_at.to_date.beginning_of_month
    end

    def minutes_role(document, body, phrase)
      Role.new(phrase: phrase, source_label: "#{body} minutes", source_url: document.source_url,
        date: document.meeting.starts_at.to_date)
    end

    def period_role(period, phrase, boundary:)
      source = period.public_send("#{boundary}_source_version")
      page = period.public_send("#{boundary}_page")
      date = boundary == :start ? period.started_on : period.ended_on
      Role.new(phrase: phrase, source_label: "City Council minutes",
        source_url: "#{source.source_url.split('#').first}#page=#{page}", date: date)
    end

    def membership_role(membership, body, phrase)
      source_url = membership.ended_on && membership.ended_on <= Date.current ? membership.end_source_url : nil
      Role.new(phrase: phrase, source_label: "#{body} service record", source_url: source_url.presence || membership.source_url,
        date: membership.ended_on || membership.verified_at&.to_date)
    end
  end
end
