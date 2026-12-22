require "test_helper"

class RetrievalServiceTest < ActiveSupport::TestCase
  setup do
    @service = RetrievalService.new

    # Create sources
    @source1 = KnowledgeSource.create!(title: "City Plan", source_type: "pdf", verification_notes: "Official", active: true)
    @source2 = KnowledgeSource.create!(title: "Resident Note", source_type: "note", active: true)

    # Create topics
    @topic1 = Topic.create!(name: "Budget", status: "approved")
    @topic2 = Topic.create!(name: "Parks", status: "approved")

    # Link sources to topics
    @link1 = KnowledgeSourceTopic.create!(knowledge_source: @source1, topic: @topic1, verified: true)
    @link2 = KnowledgeSourceTopic.create!(knowledge_source: @source2, topic: @topic2, verified: false)

    # Create chunks with embeddings
    # We mock embeddings as arrays of floats for VectorService
    @chunk1 = KnowledgeChunk.create!(knowledge_source: @source1, content: "A" * 1000, embedding: [ 1.0, 0.0, 0.0 ])
    @chunk2 = KnowledgeChunk.create!(knowledge_source: @source1, content: "B" * 1000, embedding: [ 0.9, 0.1, 0.0 ])
    @chunk3 = KnowledgeChunk.create!(knowledge_source: @source2, content: "C" * 1000, embedding: [ 0.8, 0.2, 0.0 ]) # Matches @topic2
    @chunk4 = KnowledgeChunk.create!(knowledge_source: @source2, content: "D" * 1000, embedding: [ 0.7, 0.3, 0.0 ])
    @chunk5 = KnowledgeChunk.create!(knowledge_source: @source1, content: "E" * 1000, embedding: [ 0.6, 0.4, 0.0 ])
    @chunk6 = KnowledgeChunk.create!(knowledge_source: @source2, content: "F" * 1000, embedding: [ 0.5, 0.5, 0.0 ])
  end

  test "retrieve_topic_context respects limit" do
    # Mock embedding service to return a query vector that matches our chunks
    # Since we use dot product/cosine, [1,0,0] matches chunk1 best.

    mock_embedding_service = Object.new
    def mock_embedding_service.embed(text); [ 1.0, 0.0, 0.0 ]; end

    @service.instance_variable_set(:@embedding_service, mock_embedding_service)

    # Use topic1 (source1). chunk1, chunk2, chunk5 are candidates.
    results = @service.retrieve_topic_context(topic: @topic1, query_text: "test", limit: 3, max_chars: 10000)

    assert_equal 3, results.size
    assert_equal @chunk1, results[0][:chunk]
    assert_equal @chunk2, results[1][:chunk]
    assert_equal @chunk5, results[2][:chunk]
  end

  test "retrieve_topic_context filters non-topic sources" do
    mock_embedding_service = Object.new
    def mock_embedding_service.embed(text); [ 0.8, 0.2, 0.0 ]; end # Matches chunk3 best (topic2)
    @service.instance_variable_set(:@embedding_service, mock_embedding_service)

    # Query for Topic 1 (Source 1 only).
    # Even though Chunk 3 (Topic 2) is a perfect vector match, it should be excluded.
    results = @service.retrieve_topic_context(topic: @topic1, query_text: "test", limit: 5, max_chars: 10000)

    # Should only return chunks from Source 1
    results.each do |result|
      assert_equal @source1, result[:chunk].knowledge_source
    end

    # Ensure Chunk 3 is NOT present
    chunk_ids = results.map { |r| r[:chunk].id }
    refute_includes chunk_ids, @chunk3.id
  end

  test "retrieve_topic_context respects max_chars" do
    mock_embedding_service = Object.new
    def mock_embedding_service.embed(text); [ 1.0, 0.0, 0.0 ]; end
    @service.instance_variable_set(:@embedding_service, mock_embedding_service)

    # Chunks are 1000 chars each.
    # Limit 5, max_chars 2500. Should return 2 chunks (2000 chars).
    results = @service.retrieve_topic_context(topic: @topic1, query_text: "test", limit: 5, max_chars: 2500)

    assert_equal 2, results.size
    assert_equal @chunk1, results[0][:chunk]
    assert_equal @chunk2, results[1][:chunk]
  end

  test "retrieve_topic_context is deterministic on ties" do
    # Create two chunks with identical content/embedding but different IDs
    chunk_a = KnowledgeChunk.create!(knowledge_source: @source1, content: "Tie", embedding: [ 0.0, 1.0, 0.0 ])
    chunk_b = KnowledgeChunk.create!(knowledge_source: @source1, content: "Tie", embedding: [ 0.0, 1.0, 0.0 ])

    # Query vector [0, 1, 0] matches both perfectly
    mock_embedding_service = Object.new
    def mock_embedding_service.embed(text); [ 0.0, 1.0, 0.0 ]; end
    @service.instance_variable_set(:@embedding_service, mock_embedding_service)

    # We expect ID sort to break ties. VectorService sorts by score DESC, then ID ASC.
    # ID order depends on creation order usually.
    first_id = [ chunk_a.id, chunk_b.id ].min
    second_id = [ chunk_a.id, chunk_b.id ].max

    results = @service.retrieve_topic_context(topic: @topic1, query_text: "test", limit: 2, max_chars: 10000)

    assert_equal 2, results.size
    assert_equal first_id, results[0][:chunk].id
    assert_equal second_id, results[1][:chunk].id
  end

  test "format_topic_context uses origin-based labels" do
    result1 = { chunk: @chunk1, score: 0.9, topic: @topic1 }
    result2 = { chunk: @chunk3, score: 0.8, topic: @topic2 }

    formatted = @service.format_topic_context([ result1, result2 ])

    assert_equal 2, formatted.size

    # Source 1 is manual origin
    assert_match /ADMIN NOTE: City Plan/, formatted[0]

    # Source 2 is manual origin
    assert_match /ADMIN NOTE: Resident Note/, formatted[1]
  end

  test "verified meeting notes survive indexing delays and stay with their meeting and linked topics" do
    meeting = Meeting.create!(body_name: "Council", starts_at: 1.day.ago, detail_page_url: "https://example.test/record")
    other = Meeting.create!(body_name: "Council", starts_at: 2.days.ago, detail_page_url: "https://example.test/other")
    note = meeting.knowledge_sources.create!(title: "Local paper", source_type: "note", body: "Selection pending signature.",
      active: true, verified_on: Date.current, stated_at: Date.current, verification_notes: "Private reviewer")
    link = note.knowledge_source_topics.create!(topic: @topic1, verified: true)
    @service.instance_variable_get(:@embedding_service).stub(:embed, [ 1.0, 0.0, 0.0 ]) do
      4.times { |i| @source1.knowledge_chunks.create!(content: i.to_s * 1200, embedding: [ 1.0, 0.0, 0.0 ]) }
      results = @service.retrieve_topic_context(topic: @topic1, query_text: "budget", meeting: meeting)
      assert_equal 7, results.size
      assert_equal note.body, results.first.fetch(:chunk).content
      assert_operator results.sum { |result| result[:chunk].content.length }, :<=, 7500
      assert_equal note.body, @service.retrieve_topic_context(topic: @topic1, query_text: "budget", limit: 1).sole[:chunk].content
      assert_equal 6, @service.retrieve_topic_context(topic: @topic1, query_text: "budget", meeting: other).size
      assert_equal 1, @service.retrieve_context("council", meeting: meeting, limit: 1).size

      note.knowledge_chunks.create!(content: "Obsolete version", embedding: [ 1.0, 0.0, 0.0 ])
      current = -> { @service.format_context(@service.retrieve_context("council", meeting: meeting)) }
      assert_equal 1, current.call.scan(note.body).size
      refute_includes current.call, "Obsolete version"
      refute_includes current.call, "Private reviewer"
      refute_includes @service.format_context(@service.retrieve_context("council", meeting: other)), note.title
      topic_text = ->(topic, target = nil) { @service.format_topic_context(@service.retrieve_topic_context(topic: topic, query_text: "budget", meeting: target)).join }
      assert_equal 1, topic_text.call(@topic1).scan(note.body).size
      refute_includes topic_text.call(@topic1), "Obsolete version"
      refute_includes topic_text.call(@topic1, other), note.title
      refute_includes topic_text.call(@topic2), note.title
      link.destroy!
      refute_includes topic_text.call(@topic1), note.title
      assert_includes current.call, note.body
      CouncilHistory::Execution.set(meeting_id: meeting.id) do
        assert_empty @service.retrieve_context("council", meeting: meeting)
        assert_empty @service.retrieve_topic_context(topic: @topic1, query_text: "budget")
      end
      note.update!(evidence_withdrawn_at: Time.current)
      refute_includes current.call, note.title
    end
  end

  test "topic ranking needs a query embedding only when content competes for space" do
    embedder = @service.instance_variable_get(:@embedding_service)
    extra = 6.times.map { |i| @source1.knowledge_chunks.create!(content: i.to_s * 750, embedding: [ 0.0, 1.0, 0.0 ]) }
    embedder.stub(:embed, ->(*) { flunk "All linked context fits" }) do
      results = @service.retrieve_topic_context(topic: @topic1, query_text: "budget")
      assert_equal [ @chunk1, @chunk2, @chunk5 ] + extra, results.pluck(:chunk)
      assert_equal 7500, results.sum { |result| result[:chunk].content.length }
    end
    2.times { |i| @source1.knowledge_chunks.create!(content: (i + 6).to_s * 750, embedding: [ 0.0, 1.0, 0.0 ]) }
    embedder.stub(:embed, [ 1.0, 0.0, 0.0 ]) do
      assert_equal 9, @service.retrieve_topic_context(topic: @topic1, query_text: "budget").size
      assert_equal 10, @service.retrieve_topic_context(topic: @topic1, query_text: "budget", max_chars: 9000).size
      assert_equal extra.first, @service.retrieve_topic_context(topic: @topic1, query_text: "budget", max_chars: 750).sole[:chunk]
      assert_empty @service.retrieve_topic_context(topic: @topic1, query_text: "budget", max_chars: 749)
    end
  end

  test "a failed background search leaves the explicitly assigned meeting note available" do
    meeting = Meeting.create!(body_name: "Council", starts_at: 1.day.ago, detail_page_url: "https://example.test/partial")
    meeting.knowledge_sources.create!(title: "Local paper", source_type: "note", body: "A later report.",
      active: true, verified_on: Date.current, stated_at: Date.current)
    @service.instance_variable_get(:@embedding_service).stub(:embed, ->(*) { raise Faraday::TimeoutError }) do
      assert_equal "A later report.", @service.retrieve_context("budget", meeting: meeting).sole.fetch(:chunk).content
    end
  end

  test "duplicate index rows do not take up two slots while separate sources retain attribution" do
    @chunk1.update!(chunk_index: 0)
    @source1.knowledge_chunks.create!(chunk_index: 0, content: @chunk1.content, embedding: @chunk1.embedding)
    @source2.knowledge_chunks.create!(chunk_index: 0, content: @chunk1.content, embedding: @chunk1.embedding)
    @service.instance_variable_get(:@embedding_service).stub(:embed, @chunk1.embedding) do
      matches = @service.retrieve_context("budget", limit: 2)
      assert_equal [ @source1.id, @source2.id ], matches.map { |match| match[:chunk].knowledge_source_id }
    end
  end

  test "undated patterns show when the inference was made without creating a meeting date" do
    source = KnowledgeSource.create!(title: "Recurring budget requests", source_type: "note", origin: "pattern",
      active: true, reasoning: "Several meetings", created_at: Time.zone.local(2026, 5, 18))
    chunk = source.knowledge_chunks.create!(content: "Repeated funding questions", embedding: @chunk1.embedding)
    assert_includes @service.format_context([ { chunk: chunk } ]), "inferred 2026-05-18"
    assert_nil source.reload.stated_at
  end

  test "repeated interpretations cannot displace first-order topic notes under a tight budget" do
    patterns = 3.times.map do |index|
      pattern = KnowledgeSource.create!(title: "Pattern #{index}", source_type: "note", origin: "pattern",
        reasoning: "Related meetings", active: true)
      pattern.topics << @topic1
      pattern.knowledge_chunks.create!(content: "An interpretation #{index}", embedding: [ 0.0, 1.0, 0.0 ])
    end
    @service.instance_variable_get(:@embedding_service).stub(:embed, patterns.first.embedding) do
      assert_equal patterns, @service.retrieve_context("budget", limit: 3).pluck(:chunk)
      selected = @service.retrieve_topic_context(topic: @topic1, query_text: "budget", limit: 4)
      assert_equal [ @chunk5, @chunk2, @chunk1, patterns.first ], selected.pluck(:chunk)
    end
  end
end
