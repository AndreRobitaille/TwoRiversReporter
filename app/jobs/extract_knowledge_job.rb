class ExtractKnowledgeJob < ApplicationJob
  queue_as :default

  CONFIDENCE_THRESHOLD = 0.7
  RAW_TEXT_LIMIT = 25_000

  def perform(meeting_id)
    meeting = Meeting.find(meeting_id)

    # Need at least one summary to extract from
    summary = meeting.meeting_summaries.published.order(updated_at: :desc).first
    return unless summary&.generation_data.present?

    # The recap headline can carry a separately attributed, later report.
    source_meeting = { id: meeting.id, body_name: meeting.body_name, date: meeting.starts_at&.to_date }
    summary_json = summary.generation_data.except("headline").merge("source_meeting" => source_meeting).to_json
    raw_text, documents = meeting_text(meeting)
    source_catalog = documents.flat_map { |document| Knowledge::DocumentEvidence.capture(document) }
    return unless Knowledge::DocumentEvidence.current?(source_catalog)

    ai_service = Ai::OpenAiService.new
    retrieval_service = RetrievalService.new
    topic_names = meeting.topics.approved.distinct.order(:name).pluck(:name)
    existing_kb = retrieve_existing_kb(meeting, topic_names, retrieval_service)

    response = ai_service.extract_knowledge(
      summary_json: summary_json,
      raw_text: raw_text,
      topic_names: topic_names,
      existing_kb: existing_kb,
      source: meeting
    )

    return if response.blank?

    parsed = Knowledge::Response.entries(response).select { |entry| entry["confidence"] >= CONFIDENCE_THRESHOLD }
    return if parsed.empty?

    # Acquire every topic we will reference with the consumed context, before
    # the summary row. Recheck aliases after waiting; do not silently redirect
    # a captured attribution to a different topic during publication.
    topics = parsed.flat_map { |entry| Array(entry["topic_names"]) }.uniq.to_h do |name|
      [ name, Topic.find_by_name_or_alias(name, Topic.approved) ]
    end
    Meetings::SummaryPublication.with_current(summary, topic_ids: topics.values.compact.map(&:id)) do
      next unless Knowledge::DocumentEvidence.current?(source_catalog)
      next unless topics.all? { |name, topic| Topic.find_by_name_or_alias(name, Topic.approved)&.id == topic&.id }

      # Include retired copies even when an earlier summary was replaced.
      # Compare locally so their text never goes back into the prompt.
      existing = meeting.knowledge_sources.available.pluck(:body).map { |body| body.to_s.squish }.to_set
      created_ids = []
      parsed.each do |entry|
        next if existing.include?(entry.fetch("body").squish)

        source = create_knowledge_source(entry, meeting, summary, source_catalog)
        link_topics(source, entry["topic_names"], topics)
        created_ids << source.id
      end

      # Enqueue triage if we created any entries
      if created_ids.any?
        AutoTriageKnowledgeJob.set(wait: 3.minutes).perform_later
      end
    end
  end

  private

  def meeting_text(meeting)
    records = meeting.latest_documents("minutes_pdf", "transcript").select { |doc| doc.extracted_text.present? }
    primary, transcript = records
    primary ||= meeting.meeting_documents.where("document_type LIKE ?", "%packet%").first
    return [ "", [] ] if primary&.extracted_text.blank?

    return [ primary.extracted_text.truncate(RAW_TEXT_LIMIT), [ primary ] ] unless transcript

    # Reserve a third for discussion. Shorter records leave their unused
    # space for the other source. Keep final actions when cutting minutes.
    minutes = primary.extracted_text
    discussion = transcript.extracted_text
    heading = "Meeting minutes\n"
    divider = "\n\nRecording transcript\n"
    budget = RAW_TEXT_LIMIT - heading.length - divider.length
    minutes_limit = budget - [ discussion.length, budget / 3 ].min
    if minutes.length > minutes_limit
      ending = minutes.last(minutes_limit / 2)
      minutes = minutes.truncate(minutes_limit, omission: "\n[Minutes excerpt omitted]\n#{ending}")
    end
    [ heading + minutes + divider + discussion.truncate(budget - minutes.length), records ]
  end

  def retrieve_existing_kb(meeting, topic_names, retrieval_service)
    return "No existing knowledge entries." if topic_names.empty?

    results = retrieval_service.retrieve_context(topic_names.join(", "), meeting: meeting)
    formatted = retrieval_service.format_context(results)
    formatted.presence || "No existing knowledge entries."
  rescue => e
    Rails.logger.warn("Knowledge extraction KB retrieval failed for Meeting #{meeting.id}: #{e.message}")
    "No existing knowledge entries."
  end

  def create_knowledge_source(entry, meeting, summary, source_catalog)
    KnowledgeSource.create!(
      title: entry["title"].to_s.truncate(255),
      body: entry["body"].to_s,
      source_type: "note",
      origin: "extracted",
      status: "proposed",
      active: true,
      reasoning: entry["reasoning"].to_s,
      confidence: entry["confidence"].to_f,
      stated_at: meeting.starts_at&.to_date,
      meeting: meeting,
      source_summary: summary,
      source_summary_manifest: Knowledge::SummaryEvidence.capture(summary),
      source_catalog: source_catalog
    )
  end

  def link_topics(source, topic_names, resolved_topics)
    return if topic_names.blank?

    Array(topic_names).each do |name|
      topic = resolved_topics[name]
      next unless topic

      source.knowledge_source_topics.find_or_create_by!(topic: topic)
    end
  end
end
