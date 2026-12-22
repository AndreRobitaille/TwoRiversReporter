module Admin
  class SearchesController < BaseController
    def index
      @query = params[:q].to_s.strip
      return if @query.blank?

      retrieval = RetrievalService.new
      @kb_results = retrieval.retrieve_context(@query, limit: 10)
      @document_results = retrieve_document_results

      if params[:ask_ai].present? && @kb_results.any?
        numbered = retrieval.format_topic_context(@kb_results).map.with_index(1) { |text, i| "[#{i}] #{text.chomp}" }
        @ai_answer = Ai::OpenAiService.new.answer_question(@query, numbered)
      end
    end

    private

    def retrieve_document_results
      MeetingDocument.search(@query)
                     .includes(:meeting)
                     .select(
                       "meeting_documents.*",
                       "ts_headline('english', meeting_documents.extracted_text, websearch_to_tsquery('english', #{MeetingDocument.connection.quote(@query)}), 'MaxWords=35, MinWords=15, StartSel=<mark>, StopSel=</mark>') AS headline_excerpt"
                     )
                     .limit(10)
    end
  end
end
