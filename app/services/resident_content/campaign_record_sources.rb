module ResidentContent
  # Editors can cite a dated public record outside the imported meeting archive.
  # When the archive has the document, a changed or withdrawn passage invalidates the note.
  class CampaignRecordSources
    def initialize(sources, require_archived_minutes: false)
      @sources = sources.transform_values { |source| source.merge("document_url" => source.fetch("url").split("#").first) }
      @require_archived_minutes = require_archived_minutes
    end

    def review(item)
      reports = item.fetch("reports", []).filter_map do |report|
        sources = report.fetch("sources").map { |key| verified(key) }
        report.merge("sources" => sources) if sources.all?
      end
      unrelated = item.fetch("unrelated_records", []).filter_map { |key| verified(key) }
      handled = (unrelated + reports.flat_map { |report| report.fetch("sources") }).select { |s| s["docket"] }
      { reports: reports, handled_records: handled, search_terms: item.fetch("search_terms", []) }
    end

    private

    def verified(key)
      source = @sources.fetch(key)
      @documents ||= archived_documents
      copies = @documents[source.fetch("document_url")]
      return @require_archived_minutes ? nil : source unless copies
      copies.each do |_, text|
        normalized = text.to_s.squish.downcase
        return unless source.fetch("passages").all? { |quote| normalized.include?(quote.downcase) }
      end
      source
    end

    def archived_documents
      documents = MeetingDocument.where(source_url: @sources.values.pluck("document_url").uniq)
      if @require_archived_minutes
        documents = documents.where(document_type: %w[minutes_pdf minutes_html]).joins(:meeting).where("meetings.status IS DISTINCT FROM 'cancelled'")
      end
      documents.pluck(:source_url, :extracted_text).group_by(&:first)
    end
  end
end
