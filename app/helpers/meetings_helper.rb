module MeetingsHelper
  def meeting_citations(summary, entry)
    return [] if gated_for_visitor? || summary.nil?

    @citation_resolvers ||= {}
    resolver = @citation_resolvers[summary.id] ||= Citations::Resolver.for_summary(summary)
    transcript_ids = Array(summary.generation_data&.dig("source_catalog"))
      .filter_map { |source| source["source_id"] if source.is_a?(Hash) && source["document_type"] == "transcript" }
    values = entry["citations"] || entry["citation"]
    references = values.is_a?(Array) ? values : [ values ].compact
    references = references.reject { |reference| reference.is_a?(Hash) && transcript_ids.include?(reference["source_id"]) }
    resolver.resolve_all(references)
  end

  def meeting_highlight_detail_anchor(meeting, highlight, items)
    return if gated_for_visitor?

    id = highlight["agenda_item_id"]
    return unless id.is_a?(Integer) && meeting.agenda_items.any? { |item| item.id == id }

    indices = items.each_index.select { |index| items[index]["agenda_item_id"] == id }
    "agenda-item-#{indices.first}" if indices.one?
  end

  MEETING_BUFFER = 3.hours

  def archived_agenda_path(meeting, document)
    return unless meeting.cancelled? && document.document_type == "agenda_pdf"

    archive = document.current_source_version
    return unless archive&.file&.attached? && archive.file.content_type == "application/pdf"

    rails_blob_path(archive.file, only_path: true)
  end

  def cancellation_label(meeting)
    name = meeting.body_name.to_s.sub(/\s*[-(]?\s*\b(cancelled|canceled|no quorum)\b.*\z/i, "").presence || "Meeting"
    "#{name} canceled · #{meeting.starts_at.strftime("%b %-d, %Y at %-I:%M %p")}"
  end

  # Clean a meeting name for display. Strips trailing " Meeting", parenthetical
  # status suffixes, date suffixes the AI sometimes appends, and " - NO QUORUM".
  # Safe to call with either canonical Meeting.body_name values or raw AI text.
  def clean_meeting_display(name)
    return "" if name.blank?
    name.to_s
        .gsub(/\s*\([^)]*\)\s*\z/, "")    # strip trailing "(CANCELED - NO QUORUM)"
        .gsub(/,\s*[A-Z][a-z]{2,}\s+\d{1,2}(?:,?\s+\d{4})?\z/, "")  # strip ", Nov 20 2025"
        .sub(/\s+Meeting\z/, "")          # strip trailing " Meeting"
        .sub(/\s+-\s+NO QUORUM.*\z/i, "") # strip trailing " - NO QUORUM"
        .strip
  end

  # SQL projections/aggregates can return plain UTC Times rather than the
  # time-zone-aware Meeting attribute. Localize before dropping the time.
  def short_meeting_date(timestamp)
    timestamp&.in_time_zone&.strftime("%b %-d")
  end

  def meeting_status_badge(meeting)
    return tag.span(meeting.cancellation_notice, class: "badge badge--warning") if meeting.cancelled?

    return [] unless meeting.starts_at

    upcoming = meeting.starts_at > Time.current - MEETING_BUFFER
    badges = []

    if upcoming
      case meeting.document_status
      when :agenda
        badges << tag.span("Agenda posted", class: "badge badge--info")
      when :packet
        badges << tag.span("Documents available", class: "badge badge--info")
      end
    else
      if meeting.document_status == :minutes
        badges << tag.span("Minutes available", class: "badge badge--success")
      else
        badges << tag.span("Awaiting minutes", class: "badge badge--warning")
      end
    end

    if meeting.meeting_summaries.any?(&:published?)
      badges << tag.span("Summary", class: "badge badge--success")
    end

    return nil if badges.empty?
    safe_join(badges, " ")
  end

  # --- generation_data extraction helpers ---

  def meeting_headline(generation_data)
    return nil if generation_data.blank?
    generation_data["headline"]
  end

  def meeting_highlights(generation_data)
    return [] if generation_data.blank?
    generation_data["highlights"] || []
  end

  def meeting_public_input(generation_data)
    return [] if generation_data.blank?
    generation_data["public_input"] || []
  end

  def meeting_item_details(generation_data)
    return [] if generation_data.blank?
    generation_data["item_details"] || []
  end

  def decision_badge_class(decision)
    case decision&.downcase
    when "passed" then "decision-badge--passed"
    when "failed" then "decision-badge--failed"
    when "tabled", "referred" then "decision-badge--tabled"
    else "decision-badge--default"
    end
  end

  PRODUCTION_HOST = "tworiversmatters.com".freeze

  def share_text(meeting, summary)
    return meeting.cancellation_notice if meeting.cancelled?

    share_text_body(meeting, summary, include_headline: true)
  end

  def facebook_share_text(meeting, summary)
    return meeting.cancellation_notice if meeting.cancelled?

    prepend = facebook_share_prepend(meeting, summary)
    return share_text(meeting, summary) if prepend.blank?

    "#{prepend}\n\n#{share_text_body(meeting, summary, include_headline: false)}"
  end

  PROCEDURAL_TITLE_PATTERN = /\A\s*(call to order|roll call|adjourn|recess|reconvene|pledge of allegiance|approval of .*minutes|treasurer'?s? report|consent agenda)/i

  SUMMARY_TYPE_PRIORITY = %w[minutes_recap transcript_recap packet_analysis agenda_preview].freeze

  def meeting_share_description(meeting)
    return meeting.cancellation_notice if meeting.cancelled?

    summary = preferred_meeting_summary(meeting)
    headline = summary&.generation_data&.dig("headline")
    if headline.present?
      # A headline that fits the teaser window is already on the page, so the
      # meta description can repeat it. A longer one is cut mid-phrase in the
      # body; publishing that fragment in the meta description is a bad snippet
      # and still withholds the tail. Use the body-name and date instead.
      if gated_for_visitor? && headline.to_s.length > GATED_LEDE_CHARS
        return bare_meeting_description(meeting)
      end

      return gated_lede_text(headline)
    end

    # These are DB `AgendaItem` titles, not the `item_details` titles the gated
    # page renders in full — a different field, scraped rather than
    # summarized, and still withheld: the topic show page hides them behind
    # the gate in "Coming Up", and meeting show never renders this field to a
    # gated visitor under any branch. Listing them in the meta description
    # handed a crawler-visible copy to exactly the visitor the gate turned
    # away, so a gated visitor drops straight to the bare body-name/date
    # sentence.
    return bare_meeting_description(meeting) if gated_for_visitor?

    items = substantive_agenda_items(meeting)
    return agenda_fallback_description(meeting, items) if items.any?

    bare_meeting_description(meeting)
  end

  COUNCIL_PATTERNS = [
    "City Council Meeting",
    "City Council Work Session",
    "City Council Special Meeting"
  ].freeze

  def council_meeting?(meeting)
    body_name = meeting.body_name.to_s
    body_name.in?(COUNCIL_PATTERNS) ||
      (body_name.include?("Council") && !body_name.include?("Work Session"))
  end

  def best_headline(meeting)
    return meeting.cancellation_notice if meeting.cancelled?

    summary = preferred_meeting_summary(meeting)
    return nil unless summary
    meeting_headline(summary.generation_data)
  end

  def approved_substantive_topics(meeting)
    # Keep tied card topics in the same order with or without preloading.
    substantive_agenda_items(meeting).flat_map { |item| item.topics.sort_by(&:id) }.uniq.select(&:approved?)
  end

  def matched_agenda_item_for_summary_item(meeting, item)
    summary_title = item["agenda_item_title"].to_s
    return nil if summary_title.blank?

    summary_words = normalized_words(summary_title)
    return nil if summary_words.empty?

    best_match = nil
    best_score = 0.0

    substantive_agenda_items(meeting).each do |agenda_item|
      candidate_word_sets = [ agenda_item.title, agenda_item.display_context_title ].compact.map { |text| normalized_words(text) }.reject(&:empty?)
      next if candidate_word_sets.empty?

      score = candidate_word_sets.map { |candidate_words|
        overlap = (summary_words & candidate_words).size
        overlap.to_f / [ summary_words.size, candidate_words.size ].max
      }.max || 0.0

      if score > best_score
        best_score = score
        best_match = agenda_item
      end
    end

    best_score >= 0.4 ? best_match : nil
  end

  def vote_motions_for_summary_item(meeting, item, motions_by_item)
    matched_agenda_item = matched_agenda_item_for_summary_item(meeting, item)
    [ matched_agenda_item, matched_agenda_item ? (motions_by_item[matched_agenda_item.id] || []) : [] ]
  end

  private

  def preferred_meeting_summary(meeting)
    meeting.meeting_summaries
      .to_a
      .select { |summary| summary_usable?(summary) }
      .min_by { |s| [ SUMMARY_TYPE_PRIORITY.index(s.summary_type) || 99, -(s.updated_at || s.created_at || Time.at(0)).to_i ] }
  end

  def summary_usable?(summary)
    summary.published? && (summary.content.present? || summary.generation_data.present?)
  end

  def substantive_agenda_items(meeting)
    items = meeting.respond_to?(:agenda_items) ? meeting.agenda_items : []
    # Scoping an already loaded association discards its preloaded topics.
    items = items.substantive if items.respond_to?(:substantive) && !items.loaded?

    items = items.reject { |i| i.respond_to?(:structural?) ? i.structural? : i.respond_to?(:kind) && i.kind == "section" }
    items.reject { |i| i.title.to_s.match?(PROCEDURAL_TITLE_PATTERN) }
  end

  def normalized_words(text)
    text.to_s.downcase.gsub(/[^a-z0-9\s]/, " ").split.uniq
  end

  def agenda_fallback_description(meeting, items)
    body = cleaned_meeting_body_name(meeting)
    date = formatted_meeting_date(meeting)
    truncated = items.map { |i| truncate(i.title.to_s, length: 40, omission: "...") }

    if items.count <= 4
      "Two Rivers #{body}, #{date} — #{truncated.to_sentence}."
    else
      first_three = truncated.first(3)
      remaining = items.count - 3
      noun = remaining == 1 ? "item" : "items"
      "Two Rivers #{body}, #{date} — #{first_three.join(', ')}, and #{remaining} other #{noun} on the agenda."
    end
  end

  def bare_meeting_description(meeting)
    "Two Rivers #{cleaned_meeting_body_name(meeting)} — #{formatted_meeting_date(meeting)}."
  end

  def cleaned_meeting_body_name(meeting)
    meeting.body_name.to_s.sub(/ Meeting\z/i, "").strip
  end

  def formatted_meeting_date(meeting)
    meeting.starts_at&.strftime("%B %-d, %Y") || "date TBD"
  end

  def share_text_temporal_header(meeting, name, upcoming)
    if upcoming
      days_until = (meeting.starts_at.to_date - Date.current).to_i
      prefix = case days_until
      when 0 then "At tonight's"
      when 1 then "At tomorrow's"
      else "At the upcoming"
      end
      "#{prefix} #{name} meeting:"
    else
      days_ago = (Date.current - meeting.starts_at.to_date).to_i
      prefix = case days_ago
      when 0 then "At today's"
      when 1 then "At yesterday's"
      else "At last #{meeting.starts_at.strftime("%A")}'s" if days_ago < 7
      end
      if prefix
        "#{prefix} #{name} meeting:"
      else
        "#{name}:"
      end
    end
  end

  # Below the gate, a Key Decision is a GATED_ITEM_BODY_CHARS fragment — three
  # to five words (see app/views/meetings/_gated_items.html.erb). A share
  # payload made of stubs that short would be noise, so gated share text
  # carries no highlight text at all: strictly less than the page shows, which
  # is the only direction that is ever safe. This used to tease the first
  # highlight at 240 characters, which was correct only while the page did the
  # same.
  def share_text_past_bullets(lines, gd)
    return if gated_for_visitor?

    highlights = gd["highlights"] || []
    visible = highlights.first(5)
    return if visible.empty?

    lines << "Key decisions:"
    lines << ""
    visible.each_with_index do |h, i|
      bullet = "* #{h["text"]}"
      bullet += " (#{h["vote"]})" if h["vote"].present?
      lines << bullet
      lines << "" if i < visible.size - 1
    end
  end

  def share_text_upcoming_bullets(lines, gd)
    # Highlights: same rule as the past-meeting bullets — the page shows only a
    # few words of each, so the payload shows none.
    #
    # Agenda item titles: these are now rendered *in full* below the gate, so
    # this branch would no longer leak anything the page withholds. The guard
    # stays anyway. `item_details` titles and the DB `AgendaItem` titles that
    # `share_text_agenda_fallback` reaches for are different fields with
    # different gating, and one early return that covers both is easier to keep
    # honest than a per-field exception. Anything the payload drops that the
    # page shows is a cosmetic loss; the reverse is a leak.
    return if gated_for_visitor?

    highlights = gd["highlights"] || []
    items = gd["item_details"] || []

    # Prefer highlights (plain-language summaries) over raw agenda titles
    bullets = if highlights.any?
      highlights.first(5).map { |h| h["text"] }
    elsif items.any?
      items.first(5).map { |i| i["agenda_item_title"] }
    end

    return if bullets.blank?

    lines << "On the agenda:"
    lines << ""
    bullets.each_with_index do |b, i|
      lines << "* #{b}"
      lines << "" if i < bullets.size - 1
    end
  end

  # How much of the lede a gated visitor may read. The view teases the
  # headline at this length via AccessHelper#teaser; `gated_lede_text` is the
  # plain-text counterpart for the meta description and share payload, which
  # feed attributes rather than markup. Same truncation rule, so the three
  # channels cannot disagree about where the sentence stops.
  GATED_LEDE_CHARS = 100

  # How much of an item body — highlight text, public-input summary, agenda
  # item summary — a gated visitor may read below the gate. Roughly three to
  # five words: enough to tell what the item is about, not enough to be the
  # item. `teaser` cuts back to a word boundary, so the rendered fragment is
  # at most this many characters and usually a few less.
  GATED_ITEM_BODY_CHARS = 30

  def gated_lede_text(text)
    return text unless gated_for_visitor?
    String.new(text.to_s).truncate(GATED_LEDE_CHARS, separator: " ", omission: "")
  end

  # Same rule as meeting_share_description: agenda item titles sit below the
  # gate, so they must not be smuggled out through data-share-copy-text-value.
  # `share_text_upcoming_bullets` already guards its item_details branch this
  # way; this fallback (summary absent entirely) was the one path that didn't.
  def share_text_agenda_fallback(lines, meeting)
    return if gated_for_visitor?

    items = substantive_agenda_items(meeting)
      .reject { |ai| ai.title&.match?(/\A(CALL TO ORDER|ROLL CALL|ADJOURNMENT|PUBLIC INPUT)\z/i) }
    return if items.empty?

    lines << "On the agenda:"
    lines << ""
    items.first(5).each_with_index do |ai, i|
      lines << "* #{ai.title}"
      lines << "" if i < [ items.size, 5 ].min - 1
    end
  end

  def facebook_share_prepend(meeting, summary)
    gd = summary&.generation_data
    hook = facebook_share_hook_from_summary(meeting, gd)
    hook ||= facebook_share_hook_from_agenda(meeting)
    hook
  end

  def facebook_share_hook_from_summary(meeting, gd)
    return nil if gd.blank?

    # Gated visitors see a few words of each highlight and no more, so there
    # is no full sentence here the Facebook hook is allowed to prepend.
    return nil if gated_for_visitor?

    highlights = meeting_highlights(gd)
    return nil if highlights.empty?

    if meeting.starts_at.present? && meeting.starts_at <= Time.current
      highlight = highlights.find { |h| h["vote"].present? } || highlights.first
      return highlight&.dig("text").presence
    end

    highlight = highlights.first
    highlight&.dig("text").presence
  end

  def facebook_share_hook_from_agenda(meeting)
    # Third channel for the same withheld agenda title — the Facebook hook
    # prepends the first substantive agenda item verbatim.
    return nil if gated_for_visitor?
    return nil unless meeting.starts_at.present? && meeting.starts_at > Time.current

    item = substantive_agenda_items(meeting).first
    item&.title.presence
  end

  def share_text_body(meeting, summary, include_headline:)
    lines = []

    name = cleaned_meeting_body_name(meeting).presence || "Meeting"
    upcoming = meeting.starts_at.present? && meeting.starts_at > Time.current

    lines << share_text_temporal_header(meeting, name, upcoming)
    lines << meeting.starts_at&.strftime("%B %-d, %Y — %-l:%M %p")
    lines << ""

    gd = summary&.generation_data
    meeting_url = "https://#{PRODUCTION_HOST}/meetings/#{meeting.id}"

    if gd.present?
      headline = gated_lede_text(gd["headline"]) if include_headline
      lines << headline if headline.present?
      lines << "" if headline.present?

      if upcoming
        share_text_upcoming_bullets(lines, gd)
      else
        share_text_past_bullets(lines, gd)
      end
    elsif substantive_agenda_items(meeting).any?
      share_text_agenda_fallback(lines, meeting)
    end

    lines << "" unless lines.last == ""
    lines << "Full details at Two Rivers Matters:"
    lines << meeting_url

    lines.join("\n")
  end
end
