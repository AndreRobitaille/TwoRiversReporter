require "test_helper"

module Admin
  class SearchesControllerTest < ActionDispatch::IntegrationTest
    setup do
      @admin = User.create!(email_address: "admin@example.com", admin: true)
      sign_in_as_admin(@admin)

      seed_prompt_templates
    end

    test "renders search form on empty query" do
      get admin_search_url
      assert_response :success
      assert_select "input[name=q]"
    end

    test "returns results for a query" do
      source = KnowledgeSource.create!(
        title: "Test Source", body: "Plan Commission history",
        source_type: "note", origin: "manual", status: "approved", active: true
      )
      chunk = source.knowledge_chunks.create!(
        chunk_index: 0,
        content: "Plan Commission history",
        embedding: [ 1.0, 0.0, 0.0 ],
        metadata: { char_length: 23 }
      )

      retrieval_stub = Object.new
      captured_query = nil
      retrieval_stub.define_singleton_method(:retrieve_context) do |query_text, limit: 10, candidate_scope: nil|
        captured_query = query_text
        [ { chunk: chunk, score: 0.91 } ]
      end

      RetrievalService.stub :new, retrieval_stub do
        get admin_search_url, params: { q: "Plan Commission" }
      end

      assert_response :success
      assert_equal "Plan Commission", captured_query
      assert_match "Test Source", response.body
    end

    test "the answer cites current results and distinguishes an inference date from the original account" do
      note = KnowledgeSource.create!(title: "Bridge repairs", source_type: "note", stated_at: "2026-02-01",
        body: "In February staff expected an April start. The paper reported a June start on May 3.",
        verification_notes: "Private review details", active: true)
      pattern = KnowledgeSource.create!(title: "Project delays", source_type: "note", origin: "pattern",
        body: "Several schedules changed.", reasoning: "Two dated reports", active: true, created_at: Time.zone.local(2026, 5, 4, 12))
      [ note, pattern ].each { |source| source.knowledge_chunks.create!(content: source.body, embedding: [ 1.0, 0.0 ]) }

      prompt = ask_about_bridge.messages.last.fetch("content")
      assert_includes response.body, "A June start was reported [1]."
      assert_includes prompt, "[1] [ADMIN NOTE: Bridge repairs (2026-02-01)]\n#{note.body}"
      assert_includes prompt, "[2] [PATTERN-DERIVED: Project delays (inferred 2026-05-04)]\n#{pattern.body}"
      refute_includes prompt, note.verification_notes

      pattern.update!(active: false)
      latest = ask_about_bridge
      assert_includes latest.placeholder_values.fetch("context"), note.body
      refute_includes latest.messages.to_json, pattern.body
      refute_includes response.body, pattern.title
    end

    test "unauthenticated users are redirected" do
      delete public_session_url
      get admin_search_url
      assert_response :redirect
    end

    private

    def ask_about_bridge
      embedding = Object.new
      def embedding.embed(*) = [ 1.0, 0.0 ]
      ai = Ai::OpenAiService.new
      reply = { "choices" => [ { "message" => { "content" => "A June start was reported [1]." } } ] }
      Ai::EmbeddingService.stub(:new, embedding) do
        Ai::OpenAiService.stub(:new, ai) do
          ai.instance_variable_get(:@client).stub(:chat, reply) do
            assert_difference "PromptRun.count" do
              get admin_search_url, params: { q: "Bridge", ask_ai: "1" }
            end
          end
        end
      end
      assert_response :success
      PromptRun.for_template("knowledge_search_answer").order(:id).last
    end
  end
end
