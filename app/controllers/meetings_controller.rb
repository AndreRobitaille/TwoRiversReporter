class MeetingsController < ApplicationController
  include LoadsGeneratedImages

  allow_unauthenticated_access

  UPCOMING_WINDOW = 21.days
  RECENT_WINDOW = 21.days

  def index
    upcoming_all = Meeting
      .where(starts_at: Time.current..UPCOMING_WINDOW.from_now)
      .includes(:committee, :meeting_documents, :meeting_summaries, agenda_items: :topics)
      .order(starts_at: :asc)

    # Split upcoming: enriched (has agenda/topics) vs thin (just scheduled)
    @upcoming_enriched, @upcoming_thin = deduplicate_meetings(upcoming_all, :upcoming).partition { |m| meeting_has_content?(m, :upcoming) }

    recent_all = Meeting
      .where(starts_at: (RECENT_WINDOW.ago)..Time.current)
      .includes(:committee, :meeting_documents, :meeting_summaries, agenda_items: :topics)
      .order(starts_at: :desc)

    # Split recent: enriched (has summary) vs thin (no summary)
    @recent_enriched, @recent_thin = deduplicate_meetings(recent_all, :recent).partition { |m| meeting_has_content?(m, :recent) }

    if params[:q].present?
      matches = Meeting.search_multi(params[:q])
      canonical_ids = matches.map { |meeting| Meeting.preferred_duplicate(meeting.identity_matches).id }.uniq
      @pagy, @search_results = pagy(:offset, Meeting.where(id: canonical_ids).order(starts_at: :desc), limit: 15)
    end

    # Cards only render for enriched lists + search results (thin meetings use compact rows).
    carded_meetings = @upcoming_enriched + @recent_enriched + Array(@search_results)
    @meeting_generated_images = generated_images_for(carded_meetings, surface: :feature)
  end

  def show
    @meeting = Meeting.find(params[:id])
    canonical = Meeting.preferred_duplicate(@meeting.identity_matches)
    return redirect_to meeting_path(canonical), status: :moved_permanently if canonical.id != @meeting.id

    @meeting_display_name = helpers.clean_meeting_display(@meeting.body_name).presence || "Meeting"
    @generated_image = @meeting.current_generated_image(:feature)
    assign_generated_image_meta(@generated_image, alt: "Illustration for #{@meeting_display_name}")

    substantive_item_ids = @meeting.agenda_items.substantive.select(:id)
    approved_topics = Topic.approved
      .joins(:agenda_item_topics)
      .where(agenda_item_topics: { agenda_item_id: substantive_item_ids })
      .includes(:published_topic_briefing, topic_appearances: :agenda_item)
      .distinct

    @ongoing_topics, @new_topics = approved_topics.partition do |topic|
      topic.topic_appearances.count { |appearance| appearance.agenda_item.nil? || appearance.agenda_item.substantive? } > 1
    end

    @has_substantive_agenda_content = @meeting.agenda_items.any?(&:substantive?) || @meeting.meeting_summaries.any?(&:published?)
    @has_substantive_topic_content = approved_topics.any?

    # Supersede chain: minutes > transcript > packet > agenda preview.
    return if @meeting.cancelled?

    @summary = preferred_meeting_summary(@meeting)
    return if @summary

    withdrawn_preview = @meeting.meeting_summaries.find { |summary| summary.summary_type == "agenda_preview" && !summary.published? }
    if withdrawn_preview && Meetings::AgendaPreviewRecovery.current_agenda(@meeting, withdrawn_preview)
      @official_agenda_items = @meeting.agenda_items.substantive.ordered.where.not(title: [ nil, "" ])
    end
  end

  private

  def deduplicate_meetings(meetings, zone)
    meetings.group_by(&:duplicate_identity_key)
      .values
      .map { |duplicates| preferred_duplicate(duplicates, zone) }
  end

  def preferred_duplicate(duplicates, zone)
    Meeting.preferred_duplicate(duplicates)
  end

  def meeting_has_content?(meeting, zone)
    return true if meeting.cancelled?

    case zone
    when :upcoming
      topics = meeting.agenda_items.select(&:substantive?).flat_map(&:topics).uniq.select(&:approved?)
      topics.any? || meeting.meeting_summaries.any?(&:published?) || meeting.document_status.in?([ :agenda, :packet, :minutes ])
    when :recent
      meeting.meeting_summaries.any?(&:published?)
    end
  end

  def preferred_meeting_summary(meeting)
    ResidentContent::MeetingSelection.preferred_summary(meeting)
  end

  def assign_generated_image_meta(image, alt:)
    return unless image&.file&.attached?

    @page_og_image = generated_image_url(image.file)
    @page_og_image_alt = alt
    @page_og_image_width = 1536
    @page_og_image_height = 1024
  end

  def generated_image_url(attachment)
    if Rails.env.production?
      rails_blob_url(attachment, host: MeetingsHelper::PRODUCTION_HOST, protocol: "https")
    else
      rails_blob_url(attachment, host: request.host_with_port, protocol: request.protocol.delete_suffix("://"))
    end
  end
end
