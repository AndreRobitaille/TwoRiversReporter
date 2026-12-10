module CommitteesHelper
  ROLE_SORT_ORDER = { "chair" => 0, "vice_chair" => 1 }.freeze
  COMMITTEE_TYPE_DISPLAY = {
    "city" => "City Government",
    "tax_funded_nonprofit" => "Tax-Funded Nonprofit",
    "external" => "Other Organization"
  }.freeze

  # Each rectangle is left, top, width, height on the 1200 × 600 committee-connections image.
  DIAGRAM_BOXES = [
    [ "City Council", [ 526, 37, 148, 55 ] ],
    [ "Public Works Committee", [ 232, 194, 91, 43 ] ],
    [ "Personnel and Finance Committee", [ 232, 248, 66, 42 ] ],
    [ "Public Utilities Committee", [ 232, 302, 66, 42 ] ],
    [ "Community Development Authority", [ 413, 141, 99, 42 ] ],
    [ "Plan Commission", [ 523, 141, 69, 42 ] ],
    [ "Environmental Advisory Board", [ 413, 194, 124, 43 ] ],
    [ "Committee on Aging", [ 548, 194, 57, 43 ] ],
    [ "Advisory Recreation Board", [ 413, 248, 103, 42 ] ],
    [ "Business Improvement District Board", [ 557, 248, 105, 42 ] ],
    [ "Business and Industrial Development Committee", [ 413, 302, 101, 42 ] ],
    [ "Room Tax Commission", [ 527, 302, 76, 42 ] ],
    [ "Board of Appeals", [ 748, 141, 108, 42 ] ],
    [ "Board of Canvassers", [ 748, 194, 124, 43 ] ],
    [ "Library Board of Trustees", [ 748, 248, 63, 42 ] ],
    [ "Police and Fire Commission", [ 821, 248, 98, 42 ] ],
    [ "Two Rivers School Board", [ 748, 302, 135, 42 ] ],
    [ "Explore Two Rivers Board of Directors", [ 506, 430, 118, 42 ] ],
    [ "Main Street Board of Directors", [ 657, 430, 84, 42 ] ],
    [ "Branding and Marketing Committee", [ 826, 430, 142, 42 ] ],
    [ "Central Park West 365 Planning Committee", [ 826, 484, 115, 42 ] ]
  ].freeze

  ORGANIZATION_DIAGRAM_BOXES = {
    "kiwanis-club-of-two-rivers" => [ 232, 430, 69, 42 ],
    "rotary-club-of-two-rivers" => [ 311, 430, 60, 42 ],
    "two-rivers-optimist-club" => [ 232, 484, 95, 42 ]
  }.freeze

  def committee_diagram_links
    slugs = Committee.where(name: DIAGRAM_BOXES.map(&:first)).pluck(:name, :slug).to_h

    committee_links = DIAGRAM_BOXES.filter_map do |name, bounds|
      slug = slugs[name]
      [ name, committee_path(slug), bounds ] if slug
    end
    organization_links = ORGANIZATION_DIAGRAM_BOXES.map do |slug, bounds|
      profile = ResidentContent::CommunityOrganizations::PROFILES.fetch(slug)
      [ profile.fetch(:name), community_organization_path(slug), bounds ]
    end
    committee_links + organization_links
  end

  def committee_type_label(committee_type)
    COMMITTEE_TYPE_DISPLAY[committee_type] || committee_type.titleize
  end

  # Sort memberships: chair first, vice chair second, council members third, then alphabetical.
  def sort_memberships(memberships, council_member_ids)
    memberships.sort_by do |cm|
      role_order = ROLE_SORT_ORDER[cm.role] || (council_member_ids.include?(cm.member_id) ? 2 : 3)
      [ role_order, cm.member.name.split.last.downcase ]
    end
  end

  def membership_badges(membership, council_member_ids: Set.new, include_default: false)
    badges = []
    if membership.position_title.present?
      badges << { label: membership.position_title, variant: "primary" }
    elsif membership.role.in?(%w[chair vice_chair secretary])
      badges << { label: membership.role.titleize.tr("_", " "), variant: "primary" }
    end

    current_title = membership.member.current_position_title
    if current_title.present?
      badges << { label: current_title, variant: "info" }
    elsif council_member_ids.include?(membership.member_id)
      badges << { label: "City Council Member", variant: "info" }
    end

    badges << { label: "Member", variant: "default" } if include_default && badges.empty?
    badges.uniq { |badge| badge[:label] }
  end

  # Render committee description with safe markdown link support.
  # Converts markdown-style links [text](url) to HTML <a> tags.
  # Only allows http/https URLs. All other content is HTML-escaped.
  def render_committee_description(text)
    return "" if text.blank?

    escaped = ERB::Util.html_escape(text)
    # Convert markdown links: [text](url) → <a href="url">text</a>
    with_links = escaped.gsub(/\[([^\]]+)\]\(([^)]+)\)/) do
      link_text = Regexp.last_match(1)
      url = CGI.unescapeHTML(Regexp.last_match(2))
      if url.match?(%r{\Ahttps?://})
        "<a href=\"#{ERB::Util.html_escape(url)}\" target=\"_blank\" rel=\"noopener\">#{link_text}</a>"
      else
        link_text
      end
    end
    simple_format(with_links, {}, sanitize: false)
  end

  COMMITTEE_TITLE_LIMIT = 65
  COMMITTEE_DESCRIPTION_LIMIT = 160
  COMMITTEE_PLACE_NAME = /\btwo[\s-]+rivers\b/i
  COMMITTEE_TITLE_SUFFIXES = [
    ": Members, Meetings and Votes",
    ": Members and Meetings",
    ": Meetings and Votes"
  ].freeze
  COMMITTEE_PAGE_CLOSER = "Current members and recent decisions in plain English."

  def committee_page_title(name)
    plain = name.to_s.strip
    qualified = plain.match?(COMMITTEE_PLACE_NAME) ? plain : "Two Rivers #{plain}"
    candidates = [ "#{qualified}#{COMMITTEE_TITLE_SUFFIXES.first}" ]
    candidates.concat(COMMITTEE_TITLE_SUFFIXES.map { |suffix| "#{plain}#{suffix}" })
    candidates << "#{plain} — Two Rivers, WI"
    candidates.uniq.find { |title| title.length <= COMMITTEE_TITLE_LIMIT } || candidates.last
  end

  def committee_page_description(name, lead:, statutory:, election_on: nil)
    text = lead.to_s.strip
    election = "Election Day is #{election_on.strftime("%B %-d, %Y")}." if election_on
    if text.present?
      description = compose_committee_description(text, election)
      if description.length > COMMITTEE_DESCRIPTION_LIMIT
        description = compose_committee_description(first_committee_sentence(text), election)
      end
      description
    else
      statutory_text = committee_statutory_description(statutory)
      if statutory_text.present?
        compose_committee_description(statutory_text, nil)
      else
        "The #{name} in Two Rivers, WI — members, meetings, and the issues they've taken up."
      end
    end
  end

  private

  def compose_committee_description(lead, election)
    [ lead, election, COMMITTEE_PAGE_CLOSER ].compact_blank.join(" ")
  end

  def first_committee_sentence(text)
    text[/\A.*?[.!?](?=\s|\z)/] || text
  end

  def committee_statutory_description(text)
    plain = text.to_s.gsub(/\s+/, " ").strip
    return "" if plain.empty?

    room = COMMITTEE_DESCRIPTION_LIMIT - COMMITTEE_PAGE_CLOSER.length - 1
    return plain if plain.length <= room

    window = plain[0, room]
    sentence_end = window.rindex(/[.!?](?=\s|\z)/)
    return window[0, sentence_end + 1] if sentence_end

    word_end = window.rindex(/\s/)
    cut = word_end ? window[0, word_end] : window
    cut.sub(/[\s,;:]+$/, "")
  end
end
