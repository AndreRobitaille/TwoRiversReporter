module Scrapers
  class DiscoverMeetingsJob < ApplicationJob
    queue_as :default

    class UnrecognizedListing < RuntimeError; end

    MEETINGS_URL = "https://www.two-rivers.org/meetings"

    DEFAULT_LOOKBACK = 90.days

    def self.run_inline!(since: nil, enqueue_transcripts: true, enqueue_parse_jobs: true)
      meeting_ids = new.discover_meeting_ids(since: since, enqueue_parse_jobs: enqueue_parse_jobs)
      Scrapers::DiscoverTranscriptsJob.perform_later if enqueue_transcripts
      meeting_ids
    end

    def perform(run = nil, since: nil)
      ReconcileCampaignSourcesJob.perform_later
      Meetings::AgendaPreviewRecovery.enqueue_missed if run == "nightly"
      meetings = self.class.run_inline!(since: since)
      cycle = (enqueued_at || Time.current).in_time_zone("America/Chicago").to_date
      if run == "nightly" && cycle.tuesday?
        CouncilProfiles::RefreshTermSummariesJob.perform_later(cycle.iso8601)
      end
      meetings
    end

    def discover_meeting_ids(since: nil, enqueue_parse_jobs: true)
      since ||= DEFAULT_LOOKBACK.ago
      agent = Mechanize.new
      agent.user_agent_alias = "Mac Safari"
      page = agent.get(MEETINGS_URL)

      meeting_ids = []

      loop do
        should_continue, ids = parse_page(page, since, enqueue_parse_jobs: enqueue_parse_jobs)
        meeting_ids.concat(Array(ids))
        break unless should_continue

        next_link = page.link_with(text: /next ›/)
        break unless next_link

        page = next_link.click
      end

      meeting_ids
    end

    private

    def parse_page(page, since, enqueue_parse_jobs: true)
      rows = page.search("table.views-table tbody tr")
      return [ false, [] ] if rows.empty? && page.at(".view-id-calendar .view-empty")

      meeting_ids = []
      rows.each do |row|
        result = process_row(row, since, enqueue_parse_jobs: enqueue_parse_jobs)
        if result == :stop
          return [ false, meeting_ids ]
        end

        meeting_ids << result if result.is_a?(Integer)
      end

      # IDs include unchanged meetings. A date cutoff exits above, so
      # neither a quiet day nor a valid stop becomes a queue failure.
      if meeting_ids.empty?
        raise UnrecognizedListing, "No meeting recognized in #{rows.size} rows at #{MEETINGS_URL}. Check the city listing for date, title and detail link."
      end

      [ true, meeting_ids ]
    end

    def process_row(row, since, enqueue_parse_jobs: true)
      # Extract Data
      date_span = row.at(".views-field-field-calendar-date span")
      return unless date_span

      starts_at = Time.zone.parse(date_span["content"]) rescue nil
      return unless starts_at # Skip if we can't parse date

      # Title column contains the Body Name (e.g. "City Council Meeting")
      # We might want to clean this up later (remove "Meeting"), but for now keep it raw
      title_text = row.at(".views-field-title")&.text&.strip
      return if title_text.blank?

      # View Details Link
      detail_url = row.at(".views-field-view-node a")&.[]("href")&.strip
      return if detail_url.blank?
      # Ensure absolute URL
      detail_url = "https://www.two-rivers.org#{detail_url}" unless detail_url.start_with?("http")
      # /bc-coa/ listings are titled "Committee On Agenda" on the city site.
      title_text = Scrapers::CommitteeOnAgendaName.correct(title_text, detail_url)

      # Check cutoff unless the source is reusing a detail URL for a different meeting date.
      if since && starts_at < since
        existing_meeting = Meeting.find_by(detail_page_url: detail_url)

        if existing_meeting && existing_meeting.starts_at&.to_date != starts_at.to_date
          Rails.logger.info "DiscoverMeetingsJob: detail URL reused for a different date; keeping both meetings"
        else
          Rails.logger.info "Reached cutoff date #{since} (found #{starts_at}). Stopping."
          return :stop
        end
      end

      Meeting.transaction do
        # Serialize alternate times as well as alternate titles. The lock is
        # deliberately broader than the identity test below.
        committee = Committee.resolve(title_text)
        group = committee&.id || Meeting.normalized_body_name(title_text)
        identity = "meeting:#{group}:#{starts_at.to_date}"
        connection = Meeting.connection
        connection.execute("SELECT pg_advisory_xact_lock(hashtext(#{connection.quote(identity)}))")

        # Upsert Meeting
        meeting = find_existing_meeting(starts_at, title_text, detail_url, committee)
        meeting.lock!("FOR NO KEY UPDATE") if meeting.persisted?
        next meeting.superseded_by_id if meeting.superseded_by_id

        preserve_existing_details = preserve_existing_details?(meeting, title_text)
        if meeting.persisted? && meeting.starts_at != starts_at
          previous = Array(meeting.processing_state["superseded_starts"])
          next meeting.id if preserve_existing_details || previous.include?(starts_at.utc.iso8601)

          meeting.processing_state = meeting.processing_state.merge("superseded_starts" => previous + [ meeting.starts_at.utc.iso8601 ])
        end

        # Update attributes
        meeting.detail_page_url = detail_url unless preserve_existing_details
        meeting.starts_at = starts_at
        meeting.body_name = title_text unless preserve_existing_details
        meeting.committee = committee unless preserve_existing_details
        meeting.meeting_type = "regular" # Default, can be refined later
        meeting.status = meeting.cancelled? ? "cancelled" : determine_status(starts_at)

        if meeting.committee_id.blank? && meeting.body_name.present?
          Rails.logger.warn "DiscoverMeetingsJob: No committee match for body_name='#{meeting.body_name}'"
        end

        if meeting.save
          if meeting.saved_change_to_starts_at? && meeting.starts_at_before_last_save
            TopicAppearance.where(meeting_id: meeting.id, appeared_at: meeting.starts_at_before_last_save)
              .update_all(appeared_at: meeting.starts_at, updated_at: Time.current)
          end
          Topics::WithdrawCancelledBriefings.call(meeting) if meeting.cancelled? && meeting.saved_change_to_status?
          Scrapers::ParseMeetingPageJob.perform_later(meeting.id) if enqueue_parse_jobs
          meeting.id
        else
          Rails.logger.error("DiscoverMeetingsJob: Failed to save meeting (#{detail_url}): #{meeting.errors.full_messages.join(', ')}")
        end
      end
    end

    def determine_status(starts_at)
      return "upcoming" if starts_at > Time.current
      "held"
    end

    def find_existing_meeting(starts_at, title_text, detail_url, committee = Committee.resolve(title_text))
      # The city reuses URLs on other dates. Prefer a matching event on
      # this Central day, then allow a replacement URL at the exact start.
      group = committee ? [ :committee, committee.id ] : [ :body, Meeting.normalized_body_name(title_text) ]
      source = Meeting.where(detail_page_url: detail_url, starts_at: starts_at.all_day)
        .select { |record| record.same_city_event?(detail_url, starts_at, group) }
      exact = source.select { |record| record.starts_at == starts_at }
      return exact.first if exact.one? && exact.first.superseded_by_id
      current = source.reject(&:superseded_by_id)
      return current.first if exact.empty? && current.one?

      candidates = Meeting.current_notices.where(starts_at: starts_at).includes(:meeting_documents, :meeting_summaries).order(:id).to_a
      matches = if committee
        candidates.select { |meeting| meeting.committee_id == committee.id }
      else
        []
      end
      if matches.empty?
        normalized_title = Meeting.normalized_body_name(title_text)
        matches = candidates.select do |meeting|
          meeting.committee_id.nil? && Meeting.normalized_body_name(meeting.body_name) == normalized_title
        end
      end
      if matches.empty? && Scrapers::CommitteeOnAgendaName.bc_coa_source?(detail_url) && Scrapers::CommitteeOnAgendaName.aging_title?(title_text)
        matches = candidates.select do |meeting|
          Scrapers::CommitteeOnAgendaName.bc_coa_source?(meeting.detail_page_url) &&
            Scrapers::CommitteeOnAgendaName.mislabeled?(meeting.body_name)
        end
      end

      Meeting.preferred_duplicate(matches) || Meeting.new(detail_page_url: detail_url)
    end

    def preserve_existing_details?(meeting, title_text)
      meeting.persisted? && meeting.cancelled? && !cancelled_title?(title_text)
    end

    def cancelled_title?(title_text)
      title_text.to_s.match?(/\b(cancelled|canceled|no quorum)\b/i)
    end
  end
end
