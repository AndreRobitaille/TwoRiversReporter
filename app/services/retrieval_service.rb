class RetrievalService
  TOPIC_LIMIT = 10
  TOPIC_MAX_CHARS = 7500
  MEETING_LIMIT = 10

  def initialize
    @embedding_service = ::Ai::EmbeddingService.new
  end

  # Meeting assignments are explicit editorial context. Read the current note
  # once, even before ingestion, and never match its old chunks to other meetings.
  def retrieve_context(query_text, limit: MEETING_LIMIT, meeting: nil)
    return [] if query_text.blank? || CouncilHistory::Execution.meeting_id

    sources = KnowledgeSource.retrievable
    notes = []
    if meeting
      notes = note_results(self.class.meeting_notes(meeting, limit: limit))
      sources = sources.where.not(id: sources.verified_meeting_notes.select(:id))
    end

    chunks = KnowledgeChunk.where(knowledge_source_id: sources.select(:id)).includes(:knowledge_source)
    notes + ranked(query_text, chunks, limit - notes.size)
  rescue Faraday::Error, Net::OpenTimeout, Net::ReadTimeout => e
    raise if notes.blank?

    Rails.logger.warn("Background search failed for meeting #{meeting.id} (#{e.class}), retaining assigned notes")
    notes
  end

  def self.meeting_notes(meeting, limit: MEETING_LIMIT)
    return KnowledgeSource.none if CouncilHistory::Execution.meeting_id

    meeting.knowledge_sources.retrievable.verified_meeting_notes.newest_first.limit(limit)
  end

  # GenerationEvidence must see the same sources even if there is no index yet.
  # A meeting digest has a narrower scope than the rolling topic briefing.
  def self.topic_candidates(topic, meeting: nil)
    sources = topic.knowledge_sources.retrievable
    assigned = sources.verified_meeting_notes.where(knowledge_source_topics: { verified: true })
    indexed = sources.where.not(id: assigned.select(:id))
    assigned = assigned.where(meeting: meeting) if meeting
    assigned = assigned.none if CouncilHistory::Execution.meeting_id
    [ assigned, KnowledgeChunk.where(knowledge_source_id: indexed.select(:id)).includes(:knowledge_source).order(:id) ]
  end

  def retrieve_topic_context(topic:, query_text:, meeting: nil, limit: TOPIC_LIMIT, max_chars: TOPIC_MAX_CHARS)
    return [] if query_text.blank? || CouncilHistory::Execution.meeting_id

    assigned, chunks = self.class.topic_candidates(topic, meeting: meeting)
    notes = note_results(assigned.newest_first.limit(limit))
    remaining = max_chars - notes.sum { |result| result[:chunk].content.length }
    matches = ranked(query_text, chunks, limit - notes.size, available_chars: remaining)
    # Repeated inferences about the same events should not crowd out the
    # underlying notes. Keep the search order within each group.
    patterns, records = matches.partition { |result| result[:chunk].knowledge_source.origin == "pattern" }
    (notes + records + patterns).each_with_object([]) do |result, selected|
      break selected if selected.length >= limit

      size = result[:chunk].content.length
      next if size > max_chars

      selected << result.merge(topic: topic)
      max_chars -= size
    end
  end

  def format_context(results)
    return "No relevant background context found." if results.empty?

    format_topic_context(results).join("\n\n")
  end

  def format_topic_context(results)
    results.map do |result|
      chunk = result.fetch(:chunk)
      label = origin_label(chunk.knowledge_source)
      label += " [Linked meeting note]" if result[:assigned]
      "#{label}\n#{chunk.content}\n"
    end
  end

  private

  def note_results(notes)
    notes.map do |source|
      { chunk: KnowledgeChunk.new(knowledge_source: source, content: source.body), assigned: true }
    end
  end

  def ranked(query_text, scope, limit, available_chars: nil)
    return [] if limit.zero?

    # Some older ingestions indexed the same position twice. Keep separate
    # sources (and unnumbered legacy chunks) distinct.
    chunks = scope.order(:id).select { |chunk| chunk.embedding.present? }.uniq do |chunk|
      chunk.chunk_index.nil? ? chunk.id : [ chunk.knowledge_source_id, chunk.chunk_index, chunk.content ]
    end
    return [] if chunks.empty?
    if available_chars && chunks.size <= limit && chunks.sum { |chunk| chunk.content.length } <= available_chars
      return chunks.map { |chunk| { chunk: chunk } }
    end

    VectorService.nearest_neighbors(@embedding_service.embed(query_text), chunks, top_k: available_chars ? chunks.size : limit)
  end

  def origin_label(source)
    date_suffix = source.stated_at ? " (#{source.stated_at})" : ""
    case source.origin
    when "manual"
      "[ADMIN NOTE: #{source.title}#{date_suffix}]"
    when "extracted"
      "[DOCUMENT-DERIVED: #{source.title}#{date_suffix}]"
    when "pattern"
      date_suffix = " (inferred #{source.created_at.to_date})" if source.stated_at.nil? && source.created_at
      "[PATTERN-DERIVED: #{source.title}#{date_suffix}]"
    else
      "[#{source.title}#{date_suffix}]"
    end
  end
end
