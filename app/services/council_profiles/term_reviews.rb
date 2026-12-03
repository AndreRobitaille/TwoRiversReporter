module CouncilProfiles
  class TermReviews
    EDITION = YAML.safe_load_file(Rails.root.join("config/council_promise_reviews.yml")).freeze

    def initialize(member, election_on, edition: EDITION)
      @reviews = edition.fetch("reviews").dig(election_on&.iso8601, member.name) || []
      @sources = edition.fetch("sources")
      @minutes = ResidentContent::CampaignRecordSources.new(@sources, require_archived_minutes: true)
    end

    def for_position(item)
      matches = @reviews.select do |review|
        review.fetch("heading") == item.fetch(:heading) && item.fetch(:statements).any? do |statement|
          statement.campaign_source_version.source_url == review.fetch("campaign_url") &&
            statement.data["supporting_quote"].to_s.squish == review.fetch("quote")
        end
      end
      @minutes.review("reports" => matches).fetch(:reports).map do |review|
        passages = review.fetch("context_only_outcomes", []).map do |record|
          { url: @sources.fetch(record.fetch("source")).fetch("url").split("#").first, excerpt: record.fetch("excerpt") }
        end
        review.merge("corrects_saved_finding" => true, "context_only_outcomes" => passages)
      end
    end
  end
end
