module TopicsHelper
  include MeetingsHelper

  def topic_search_source(topic, query)
    term = Topic.normalize_name(query)
    return "Topic name" if [ topic.name, topic.canonical_name ].any? { |name| name.to_s.downcase.include?(term) }

    other_name = topic.topic_aliases.find { |entry| entry.name.include?(term) }
    return "Also called #{other_name.name}" if other_name
    return "Topic description" if topic.description.to_s.downcase.include?(term)

    "Briefing headline"
  end

  def meeting_search_sources(sources)
    return "Related meeting notice" if sources.empty?

    labels = { body: "Meeting name", date: "Meeting date", topic: "Topic", agenda_item: "Agenda item",
      "agenda_pdf" => "Agenda", "agenda_html" => "Agenda", "packet_pdf" => "Packet", "packet_html" => "Packet",
      "minutes_pdf" => "Minutes", "minutes_html" => "Minutes", "alternate_minutes_pdf" => "Minutes", "transcript" => "Transcript" }
    sources.map { |key| labels.fetch(key, "Meeting document") }.uniq.join(" · ")
  end

  def meeting_search_context(meeting, query, sources, allowed_topic_ids)
    return [ nil, [] ] if meeting.cancelled? || sources.empty?

    items = meeting.agenda_items.select(&:substantive?).sort_by { |item| [ item.order_index.to_i, item.id ] }
    term = query.downcase
    matching = items.select { |item| item.title.to_s.downcase.include?(term) }
    topics = (matching.presence || items).flat_map(&:topics).uniq.select(&:approved?)
    topics.select! { |topic| allowed_topic_ids.include?(topic.id) } if allowed_topic_ids
    topics.sort_by! { |topic| [ topic.name.downcase.include?(term) ? 0 : 1, -topic.resident_impact_score.to_i, topic.name ] }
    [ matching.first, topics.first(3) ]
  end

  def topic_lifecycle_badge(status)
    css_class = case status
    when "active" then "badge--success"
    when "resolved" then "badge--info"
    when "recurring" then "badge--warning"
    when "dormant" then "badge--secondary"
    else "badge--default"
    end
    tag.span(status.humanize, class: "badge #{css_class}")
  end

  # Maps a TopicStatusEvent to a short highlight label for the topics index.
  # Returns nil if the event type is not highlight-worthy.
  HIGHLIGHT_LABELS = {
    "agenda_recurrence" => "Resurfaced",
    "deferral_signal" => "Delayed",
    "cross_body_progression" => "Moved to new committee",
    "disappearance_signal" => "No longer on agenda"
  }.freeze

  def highlight_signal_label(evidence_type, lifecycle_status = nil)
    return "Newly Active" if evidence_type == "rules_engine_update" && lifecycle_status == "active"

    HIGHLIGHT_LABELS[evidence_type]
  end

  def group_last_activity_label(last_activity_at)
    return "Not yet recorded" if last_activity_at.blank?

    "#{time_ago_in_words(last_activity_at)} ago"
  end

  def motion_outcome_text(motion)
    return motion.outcome if motion.votes.empty?

    yes_count = motion.votes.count { |v| v.value == "yes" }
    no_count = motion.votes.count { |v| v.value == "no" }
    "#{motion.outcome} #{yes_count}-#{no_count}"
  end

  def public_comment_meeting?(agenda_item)
    return false if agenda_item.title.blank?

    agenda_item.title.match?(/public (hearing|comment)/i)
  end

  def render_briefing_editorial(markdown_content)
    return "" if markdown_content.blank?

    paragraphs = markdown_content.split(/\n{2,}/).map(&:strip).reject(&:blank?)
    safe_join(paragraphs.map { |p| content_tag(:p, render_inline_markdown(p)) })
  end

  # Convert **bold** markdown to <strong> tags
  def render_inline_markdown(text)
    escaped = ERB::Util.html_escape(text)
    bolded = escaped.gsub(/\*\*(.+?)\*\*/) { content_tag(:strong, Regexp.last_match(1).html_safe) }
    bolded.html_safe
  end

  def briefing_freshness_badge(briefing)
    return unless briefing.updated_at > 7.days.ago

    label = briefing.created_at == briefing.updated_at ? "New" : "Updated"
    tag.span(label, class: "badge badge--primary")
  end

  def briefing_what_to_watch(briefing)
    briefing&.generation_data&.dig("editorial_analysis", "what_to_watch")
  end

  def briefing_current_state(briefing)
    briefing&.generation_data&.dig("editorial_analysis", "current_state") ||
      briefing&.editorial_content
  end

  def briefing_process_concerns(briefing)
    value = briefing&.generation_data&.dig("editorial_analysis", "process_concerns")
    case value
    when Array then value
    when String then [ value ]
    else []
    end
  end

  def briefing_factual_record(briefing)
    briefing&.generation_data&.dig("factual_record") || []
  end

  def format_record_date(date_string)
    Date.parse(date_string).strftime("%b %-d, %Y")
  rescue Date::Error, TypeError
    date_string.to_s
  end

  def enrich_record_entry(entry, record_meetings)
    candidates = record_meetings[entry["date"]] || []
    target_norm = normalize_meeting_name(entry["meeting"])
    appearance = candidates.find { |a| normalize_meeting_name(a.meeting.body_name) == target_norm }
    meeting = appearance&.meeting

    event_text = entry["event"]
    if event_text&.match?(/appeared on the agenda/i) && appearance
      enriched = extract_meeting_item_summary(meeting, appearance.agenda_item)
      event_text = enriched if enriched.present?
    end

    # Prefer the canonical Meeting body_name (cleaned) when we have a match,
    # so display is consistent regardless of how the AI labeled the entry.
    # Falls back to cleaning the AI's text when there's no matched Meeting.
    display_name = if meeting
      clean_meeting_display(meeting.body_name)
    else
      clean_meeting_display(entry["meeting"])
    end

    { event: event_text, meeting_name: display_name, meeting: meeting }
  end

  # Stored names are lowercase. The show-page H1 and topic cards print that
  # string and CSS uppercases it. Document titles (and the og/twitter titles
  # copied from them) use topic_title_case instead.
  #
  # Exact spellings win over ordinary capitalization, matched
  # case-insensitively on the whole word with surrounding punctuation ignored.
  # Add a spelling here when a stored name should keep it.
  TOPIC_TITLE_EXACT_SPELLINGS = %w[
    WPPI DNR EMS PFAS TIDs WisDOT ALS CMOM DARE DOT PUD IT USA
  ].freeze

  TOPIC_TITLE_SMALL_WORDS = %w[a an and as at by for in of on or the to vs].freeze

  def topic_page_title(topic)
    "#{topic_title_case(topic.name)} in Two Rivers, WI"
  end

  # Returns a plain String. Callers must let the template escape it.
  def topic_title_case(name)
    words = String.new(name.to_s).split(/\s+/)
    cased = words.each_with_index.map { |word, index|
      topic_title_word(word, first: index.zero?)
    }.join(" ")
    String.new(cased)
  end

  # Gated anonymous visitors never see the topic briefing headline anywhere
  # on the show page itself (What to Watch renders a different field), so
  # the meta description can't echo it either — teasing a truncated slice
  # would invent a leak surface with no on-page counterpart. Use the public
  # topic description for that audience; allowed readers keep the headline.
  def topic_share_description(topic)
    headline = topic.published_topic_briefing&.headline
    return headline if headline.present? && !gated_for_visitor?

    name = topic_title_case(topic.name)
    return "#{name} in Two Rivers, WI — #{topic.description}" if topic.description.present?

    "#{name} in Two Rivers, WI — every city meeting where it's come up, every vote, and what's still unresolved."
  end

  private

  def topic_title_word(word, first:)
    prefix, core, suffix = topic_title_word_parts(word)
    exact = TOPIC_TITLE_EXACT_SPELLINGS.find { |spelling| spelling.casecmp?(core) }
    cased_core = if exact
      exact
    elsif !first && TOPIC_TITLE_SMALL_WORDS.include?(core.downcase)
      core.downcase
    else
      topic_title_capitalize(core)
    end
    "#{prefix}#{cased_core}#{suffix}"
  end

  def topic_title_word_parts(word)
    match = word.match(/\A([[:punct:]]*)([^[:punct:]]+(?:[[:punct:]]+[^[:punct:]]+)*)([[:punct:]]*)\z/)
    return [ "", word, "" ] unless match

    [ match[1], match[2], match[3] ]
  end

  def topic_title_capitalize(core)
    return core if core.empty?

    first = core[0]
    rest = core[1..] || ""
    if first.match?(/[[:alpha:]]/)
      "#{first.upcase}#{rest.downcase}"
    else
      "#{first}#{rest.downcase}"
    end
  end

  # Normalize meeting name strings for MATCHING between AI-generated
  # factual_record "meeting" labels and real Meeting body_name values.
  # Returns a word-set representation — use clean_meeting_display for
  # human-readable output.
  def normalize_meeting_name(name)
    name.to_s.downcase
        .gsub(/\([^)]*\)/, "")            # strip parentheticals: (CANCELED...)
        .gsub(/,.*\z/, "")                # strip trailing ", Nov 20 2025"
        .strip
        .sub(/\s+-\s+no quorum.*\z/, "")  # strip trailing " - NO QUORUM"
        .sub(/\s+meeting\z/, "")          # strip trailing " meeting"
        .gsub(/[^a-z0-9]+/, " ")
        .split.sort.join(" ")
  end

  # Attempts to replace a generic "appeared on the agenda" Record entry with
  # real content, in this order:
  #   1. Matching item_details.summary from the meeting's MeetingSummary
  #   2. The agenda_item title as a cleaner fallback
  #   3. nil — let the caller keep the original event text
  #
  # TopicAppearance.agenda_item is optional (some appearances are linked to
  # meetings without a specific agenda item). When agenda_item is nil we can't
  # identify which item summary to pull, so we fall through the summary loop
  # and return nil at the end. The caller's `if enriched.present?` guard then
  # preserves the original event text instead of replacing it with nothing.
  def extract_meeting_item_summary(meeting, agenda_item)
    return agenda_item&.title unless meeting

    meeting.meeting_summaries.each do |summary|
      next unless summary.published?

      items = summary.generation_data&.dig("item_details")
      next unless items.is_a?(Array)

      target_title = agenda_item&.title&.downcase
      next unless target_title

      matched_item = items.find { |item|
        item_title = item["agenda_item_title"]&.downcase
        next false unless item_title
        item_title.include?(target_title) || target_title.include?(item_title)
      }

      return matched_item["summary"].truncate(200) if matched_item&.dig("summary").present?
    end

    agenda_item&.title
  end
end
