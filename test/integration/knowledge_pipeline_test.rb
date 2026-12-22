require "test_helper"
require "minitest/mock"

class KnowledgePipelineTest < ActiveJob::TestCase
  setup do
    seed_prompt_templates
    @meeting = Meeting.create!(body_name: "Council", starts_at: 1.day.ago.change(hour: 19), detail_page_url: "https://example.test/crossing")
    @topic = Topic.create!(name: "River crossing maintenance", status: "approved")
    @meeting.agenda_items.create!(title: "Bridge agreement", order_index: 1).topics << @topic
    @meeting.meeting_documents.create!(document_type: "transcript", source_url: "https://example.test/transcript",
      extracted_text: "The county maintains the bridge under a joint agreement.")
    @meeting.meeting_summaries.create!(summary_type: "transcript_recap", generation_data: {
      headline: "A paper later reported a closure.", item_details: [ { summary: "The county maintains the bridge." } ]
    })
    @note = @meeting.knowledge_sources.create!(title: "Newspaper", source_type: "note", active: true,
      body: "Later coverage of the closure.", verified_on: Date.current, verification_notes: "Private reviewer")
    @ai = Ai::OpenAiService.new
    @entry = { title: "Maintenance agreement", body: "The county maintains the bridge.",
      reasoning: "The transcript identifies the county under a joint agreement.", confidence: 0.9, topic_names: [ @topic.name ] }
  end

  test "approved topic hints survive extraction and one review makes one new fact retrievable" do
    twice = { entries: [ @entry, @entry ] }
    with_response(twice, "entries") { ExtractKnowledgeJob.perform_now(@meeting.id) }
    source = @meeting.knowledge_sources.extracted.sole
    assert_equal "proposed", source.status
    assert_equal [ @topic ], source.topics.to_a
    assert_equal @meeting.meeting_summaries.sole.id, source.source_summary_id
    run = PromptRun.for_template("extract_knowledge").sole
    local_day = @meeting.starts_at.to_date
    refute_equal local_day, @meeting.starts_at.utc.to_date
    assert_equal local_day, source.stated_at
    meeting_info = { "id" => @meeting.id, "body_name" => "Council", "date" => local_day.iso8601 }
    assert_equal meeting_info, JSON.parse(run.placeholder_values.fetch("summary_json"))["source_meeting"]
    assert_includes run.messages.last.fetch("content"), run.placeholder_values.fetch("summary_json")
    assert_includes run.messages.last.fetch("content"), @topic.name
    assert_includes run.placeholder_values.fetch("existing_kb"), @note.body
    refute_includes run.placeholder_values.fetch("summary_json"), "later reported"
    refute_includes run.messages.to_json, @note.verification_notes
    assert_includes run.placeholder_values.fetch("raw_text"), "joint agreement"

    with_response(twice, "entries") { ExtractKnowledgeJob.perform_now(@meeting.id) }
    assert_equal [ source.id ], @meeting.knowledge_sources.extracted.pluck(:id)
    embedder = Object.new
    def embedder.embed(*) = [ 1.0, 0.0 ]
    Ai::EmbeddingService.stub :new, embedder do
      IngestKnowledgeSourceJob.perform_now(source.id)
      service = RetrievalService.new
      lookup = -> { service.retrieve_topic_context(topic: @topic, query_text: "crossing").pluck(:chunk).map(&:content) }
      assert_empty lookup.call
      with_response({ decisions: [ { knowledge_source_id: source.id, action: "approve", rationale: "Grounded" } ] }, "decisions") do
        AutoTriageKnowledgeJob.perform_now
      end
      proposals = PromptRun.for_template("triage_knowledge").sole.placeholder_values.fetch("entries_json")
      assert_equal [ @meeting.id, local_day.iso8601 ], JSON.parse(proposals).sole.values_at("meeting_id", "stated_at")
      assert_equal [ @entry.fetch(:body) ], lookup.call
      with_response({ entries: [] }, "entries") { ExtractKnowledgePatternsJob.perform_now }
      pattern_input = PromptRun.for_template("extract_knowledge_patterns").sole.placeholder_values.fetch("knowledge_entries")
      assert_includes pattern_input, @entry.fetch(:body)
      assert_includes pattern_input, @meeting.starts_at.to_date.iso8601
    end
  end

  test "unexpected response keys and missing confidence cannot masquerade as an empty result" do
    assert_no_difference "KnowledgeSource.count" do
      [ { facts: [ @entry ] }, { entries: [], facts: [ @entry ] }, { entries: [ @entry.except(:confidence) ] } ].each do |response|
        assert_raises(Knowledge::Response::Invalid) do
          with_response(response, "entries") { ExtractKnowledgeJob.perform_now(@meeting.id) }
        end
      end
      with_response({ entries: [] }, "entries") { ExtractKnowledgeJob.perform_now(@meeting.id) }
    end
  end

  test "an archived duplicate from before summary tracking stays out of prompts and cannot be recreated on rerun" do
    archived = @meeting.knowledge_sources.create!(title: "Old copy", body: "Archived account of a disputed maintenance term.",
      source_type: "note", origin: "extracted", status: "approved", active: false, reasoning: "Duplicate of the reviewed account")
    archived.knowledge_chunks.create!(content: archived.body, embedding: [ 1.0, 0.0 ])
    archived.topics << @topic
    with_response({ entries: [ @entry.merge(body: archived.body), @entry ] }, "entries") { ExtractKnowledgeJob.perform_now(@meeting.id) }
    proposals = @meeting.knowledge_sources.proposed
    assert_equal [ @entry.fetch(:body) ], proposals.pluck(:body)
    prompt = PromptRun.for_template("extract_knowledge").sole
    assert_includes prompt.placeholder_values.fetch("existing_kb"), @note.body
    refute_includes prompt.messages.to_json, archived.body
    assert_empty RetrievalService.topic_candidates(@topic).last
    refute archived.reload.active?
  end

  test "partial or duplicate triage decisions cannot approve the wrong proposal" do
    a, b = 2.times.map do |index|
      @meeting.knowledge_sources.create!(title: "Proposal #{index}", body: "Detail #{index}", source_type: "note",
        origin: "extracted", reasoning: "Minutes", status: "proposed", active: true)
    end
    decision = { knowledge_source_id: a.id, action: "approve", rationale: "Grounded" }
    [ [ decision ], [ decision, decision ], [ decision, decision.merge(knowledge_source_id: @note.id) ] ].each do |decisions|
      assert_raises(Knowledge::Response::Invalid) do
        with_response({ decisions: decisions }, "decisions") { AutoTriageKnowledgeJob.perform_now }
      end
      assert_equal [ "proposed", "proposed" ], [ a.reload.status, b.reload.status ]
    end
  end

  test "duplicate review searches on the proposals and their topics" do
    proposal = @meeting.knowledge_sources.create!(title: "Bridge maintenance agreement", source_type: "note",
      origin: "extracted", reasoning: "Recorded in the minutes", status: "proposed", active: true)
    proposal.topics << @topic
    existing = KnowledgeSource.create!(title: "County duty", source_type: "note", active: true)
    existing.knowledge_chunks.create!(content: "County repairs the bridge.", embedding: [ 1.0, 0.0 ])
    20.times { |i| existing.knowledge_chunks.create!(content: "Unrelated #{i}", embedding: [ 0.0, 1.0 ]) }
    queries = []
    embedder = Object.new
    embedder.define_singleton_method(:embed) do |query|
      queries << query
      query.include?(proposal.title) ? [ 1.0, 0.0 ] : [ 0.0, 1.0 ]
    end
    Ai::EmbeddingService.stub(:new, embedder) do
      with_response({ decisions: [ { knowledge_source_id: proposal.id, action: "block", rationale: "Duplicate" } ] }, "decisions") do
        AutoTriageKnowledgeJob.perform_now
      end
    end
    context = PromptRun.for_template("triage_knowledge").sole.placeholder_values.fetch("existing_kb")
    assert_includes context, "County repairs the bridge."
    assert_includes queries.sole, @topic.name
    assert_equal "blocked", proposal.reload.status
  end

  test "later reporting reaches all five prompts separately from the recorded meeting" do
    report = "The Observer reported on July 6 that repairs would start in August if the grant is signed."
    @note.update!(body: report)
    @note.knowledge_source_topics.create!(topic: @topic, verified: true)
    responses = [
      { headline: "The county maintains the bridge. #{report}", item_details: [] }.to_json,
      { factual_record: [], decision_hinges: [ report ] }.to_json,
      "**Follow-up** #{report}",
      { headline: "Bridge repairs await a grant", factual_record: [], editorial_analysis: { current_state: report } }.to_json,
      { editorial_content: report, record_content: "" }.to_json
    ]
    provider = lambda do |parameters:|
      prompt = parameters.fetch(:messages).last.fetch(:content)
      assert_includes prompt, report
      refute_includes prompt, @note.verification_notes
      { "choices" => [ { "message" => { "content" => responses.shift } } ] }
    end
    @ai.instance_variable_get(:@client).stub :chat, provider do
      Ai::OpenAiService.stub :new, @ai do
        SummarizeMeetingJob.perform_now(@meeting.id, enqueue_followups: false)
        Topics::GenerateTopicBriefingJob.perform_now(topic_id: @topic.id, meeting_id: @meeting.id)
      end
    end
    assert_empty responses
    meeting = PromptRun.for_template("analyze_meeting_content").sole
    assert_includes meeting.placeholder_values.fetch("kb_context"), report
    assert_includes meeting.messages.last.fetch("content"), "separate headline sentence"
    refute_includes meeting.placeholder_values.fetch("doc_text"), report
    refute_includes meeting.placeholder_values.fetch("source_catalog"), @note.title
    assert_includes PromptRun.for_template("render_topic_summary").sole.messages.last.fetch("content"), "separate follow-up"
    assert_includes PromptRun.for_template("render_topic_briefing").sole.messages.last.fetch("content"), "recording ends"
    assert_includes @meeting.topic_summaries.sole.content, report
    assert_equal report, @topic.reload.topic_briefing.editorial_content
    assert_empty @topic.topic_briefing.generation_data.fetch("factual_record")
  end

  private

  def with_response(body, key)
    provider = lambda do |parameters:|
      format = parameters.fetch(:response_format)
      assert_equal "json_schema", format.fetch(:type)
      assert format.dig(:json_schema, :strict)
      assert_equal [ key ], format.dig(:json_schema, :schema, :required)
      { "choices" => [ { "message" => { "content" => body.to_json } } ] }
    end
    @ai.instance_variable_get(:@client).stub(:chat, provider) { Ai::OpenAiService.stub(:new, @ai) { yield } }
  end
end
