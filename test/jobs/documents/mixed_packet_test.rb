require "test_helper"
require "minitest/mock"
require "open-uri"

module Documents
  class MixedPacketTest < ActiveJob::TestCase
    setup do
      @meeting = Meeting.create!(body_name: "Synthetic Council", starts_at: Time.current,
        detail_page_url: "https://example.test/meeting")
      @document = @meeting.meeting_documents.create!(source_url: "https://example.test/packet.pdf", document_type: "packet_pdf")
      @path = Rails.root.join("test/fixtures/files/synthetic_mixed_packet.pdf")
      URI.stub(:open, ->(*) { StringIO.new(@path.binread) }) { DownloadJob.perform_now(@document.id) }
      @document.reload
      @native = Open3.capture3("pdftotext", @path.to_s, "-").first.split("\f", -1).take(5)
      clear_enqueued_jobs
    end

    test "a labelled scan and an image-only page reach the summary source before the one enqueue" do
      assert_no_match(/flat roof/, @native.join)
      assert_enqueued_with(job: SummarizeMeetingJob, args: [ @meeting.id ]) do
        AnalyzePdfJob.perform_now(@document.id)
      end
      packet = MeetingDocument.find(@document.id)
      assert_equal "text", packet.text_quality
      pages = packet.extractions.order(:page_number)
      assert_equal [ 1, 2, 3, 4, 5 ], pages.pluck(:page_number)
      assert_equal @native.values_at(0, 3, 4), pages.pluck(:raw_text).values_at(0, 3, 4)
      assert_includes pages.second.raw_text, @native.second.strip
      assert_includes pages.second.cleaned_text, "Replace the flat roof"
      assert_includes pages.third.cleaned_text, "new roof membrane"
      version = packet.current_text_version
      assert_equal packet.extracted_text, version.extracted_text
      assert_equal pages.pluck(:raw_text), version.pages.pluck("raw_text")
      catalog = Citations::SourceCatalog.new(meeting: @meeting, documents: [ packet ])
      assert_equal [ 1, 2, 3, 5 ], catalog.sources.sole.fetch("pages").pluck("page_number")
      assert_match(/Page 1.*repainting.*Page 2.*flat roof.*Page 3.*roof membrane.*Page 5.*closing/m, catalog.text)
      assert_no_difference "MeetingDocumentTextVersion.count" do
        assert_no_enqueued_jobs { AnalyzePdfJob.perform_now(@document.id) }
      end
    end

    test "the recap request includes each scan and the topic receives the attributed account with page references" do
      seed_prompt_templates
      item = @meeting.agenda_items.create!(title: "Exterior grant")
      topic = Topic.create!(name: "Exterior improvements", status: "approved")
      AnalyzePdfJob.perform_now(@document.id)
      minutes = @meeting.meeting_documents.create!(document_type: "minutes_pdf", source_url: "https://example.test/minutes.pdf",
        extracted_text: "The grant request was withdrawn. No action was taken.")
      account = "Staff described repainting. The application and estimate specify a flat roof. The applicant withdrew."
      references = [ 1, 2, 3 ].map do |page|
        { source_id: "doc-#{@document.id}", location: { kind: "pdf_page", page_number: page } }
      end
      references << { source_id: "doc-#{minutes.id}", location: { kind: "whole_source" } }
      answer = { item_details: [ { agenda_item_id: item.id, agenda_item_title: item.title, summary: account, citations: references } ] }
      client = Object.new
      client.define_singleton_method(:embeddings) { |**| { "data" => [ { "embedding" => [ 0.1 ] } ] } }
      client.define_singleton_method(:chat) { |**| { "choices" => [ { "message" => { "content" => answer.to_json } } ] } }
      OpenAI::Client.stub(:new, client) do
        SummarizeMeetingJob.perform_now(@meeting.id, enqueue_followups: false)
      end
      run = PromptRun.for_template("analyze_meeting_content").where(source: @meeting).sole
      request = run.messages.last.fetch("content")
      assert_match(/Page 1.*repainting.*Page 2.*flat roof.*Page 3.*roof membrane/m, request)
      assert_includes request, "one citation per distinct page"
      assert_includes request, "project cost"
      assert_includes request, "No action was taken"
      item.topics << topic
      context = Topics::SummaryContextBuilder.new(topic, @meeting.reload).build_context_json
      entry = context.fetch(:agenda_items).sole
      assert_equal account, entry.fetch(:item_details_summary)
      assert_equal [ 1, 2, 3, nil ], entry.fetch(:item_details_citations).map { |ref| ref.dig(:location, :page_number) }
    end

    test "failed OCR on the second scan preserves previously accepted pages without a partial summary" do
      PublishText.new(@document).call(raw_pages: @native, page_count: 5, quality: "text", extractor_version: "pdf_text_v1")
      previous = @document.reload.current_text_version
      calls = 0
      capture = Open3.method(:capture3)
      interrupt = lambda do |*args, **options|
        if args.include?("tesseract")
          calls += 1
          raise "Synthetic interruption" if calls == 2
        end
        capture.call(*args, **options)
      end
      Open3.stub(:capture3, interrupt) do
        assert_no_enqueued_jobs { AnalyzePdfJob.perform_now(@document.id) }
      end
      assert_equal 2, calls
      assert_equal previous, @document.reload.current_text_version
      assert_equal "text", @document.text_quality
      assert_equal @native, @document.extractions.order(:page_number).pluck(:raw_text)
      assert_enqueued_with(job: SummarizeMeetingJob) { AnalyzePdfJob.perform_now(@document.id) }
      assert_not_equal previous, @document.reload.current_text_version
      assert_includes @document.extracted_text, "new roof membrane"
    end
  end
end
