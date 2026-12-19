class TopicsController < ApplicationController
  include HighlightSignals
  include LoadsGeneratedImages

  allow_unauthenticated_access

  def index
    @search_query = params[:q].strip.presence if params[:q].is_a?(String)

    if @search_query
      # Gated anonymous visitors search the public record only — name,
      # canonical name, description, aliases. `search_by_text` also matches
      # generated briefing headlines, which would make the *shape* of this
      # results list a function of text the gate withholds (see the scope
      # comment in Topic). Signed-in members and open mode keep full search.
      matches = if gated_for_visitor?
        Topic.publicly_visible.search_by_public_text(@search_query)
      else
        Topic.publicly_visible.search_by_text(@search_query)
      end

      search_scope = Topic.where(id: matches.reorder(nil).select(:id))
        .includes(:published_topic_briefing, :topic_aliases)
        .order(Topic.name_match_order(@search_query), :name, :id)

      # Gated anonymous visitors are pinned to page 1: the view caps them to
      # two cards regardless, but without this, `?page=2` would still hand
      # back a *different* two topics (results 21-22, etc.), letting the
      # cap be walked around two cards at a time. Signed-in / open-mode
      # behavior is untouched (page: nil defers to the normal params[:page]
      # resolution).
      @pagy, @search_results = pagy(:offset, search_scope, page: (1 if gated_for_visitor?), limit: 20)
      @meeting_refs = build_meeting_refs(@search_results.map(&:id))
      @topic_generated_images = generated_images_for(@search_results, surface: :og)
    else
      browse_scope = Topic.publicly_visible
                          .where(lifecycle_status: %w[active recurring])
                          .joins(:agenda_items)
                          .group("topics.id")
                          .select("topics.*, COUNT(agenda_items.id) as agenda_item_count_cache")

      # Hero: topics with recent activity (30 days), ranked by impact.
      # `id: :desc` tiebreaker is load-bearing — topic last_activity_at values
      # cluster on meeting-start hours (e.g. 17:00:00 exactly), and without a
      # stable tiebreaker the hero set isn't deterministic across requests.
      @hero_topics = browse_scope
                       .where(last_activity_at: 30.days.ago..)
                       .order(Arel.sql("resident_impact_score DESC NULLS LAST"), last_activity_at: :desc, id: :desc)
                       .limit(6)

      # Main list: remaining topics, excluding the hero selection.
      # `id: :desc` tiebreaker prevents the same topic appearing on multiple
      # pages — offset pagination with ties reorders tied rows nondeterministically.
      hero_ids = @hero_topics.map(&:id)
      remaining_scope = browse_scope
                          .where.not(id: hero_ids)
                          .order(last_activity_at: :desc, id: :desc)

      # Same page-pin as the search branch above, for consistency (the "All
      # Topics" section is fully replaced by the gate when gated, so this
      # scope is currently unreachable from the HTML view anyway — but the
      # pin keeps the data-fetch itself safe if that ever changes).
      @pagy, @topics = pagy(:offset, remaining_scope, page: (1 if gated_for_visitor?), limit: 20)

      # Preload briefings to avoid N+1 on cards
      ActiveRecord::Associations::Preloader.new(
        records: @hero_topics + @topics,
        associations: :published_topic_briefing
      ).call

      # Highlight signals for all visible topics
      visible_ids = (hero_ids + @topics.map(&:id)).uniq
      @highlight_signals = build_highlight_signals(visible_ids)

      # Most recent meeting appearance per topic (for "Last discussed" labels)
      @meeting_refs = build_meeting_refs(visible_ids)

      @topic_generated_images = generated_images_for(@hero_topics + @topics, surface: :og)
    end

    respond_to do |format|
      format.html { load_meeting_matches if @search_query && @pagy.page == 1 }
      format.turbo_stream
    end
  end

  def explore
  end

  def show
    @topic = Topic.publicly_visible.find(params[:id])
    @generated_image = @topic.current_generated_image(:og)
    assign_generated_image_meta(@generated_image, alt: "Illustration for #{@topic.name}")

    # Show each future meeting once, using its first linked agenda item.
    # All appearances remain available to the record and meeting pages.
    @upcoming = @topic.topic_appearances
                      .includes(meeting: [], agenda_item: [])
                      .joins(:meeting)
                      .merge(Meeting.not_cancelled)
                      .left_joins(:agenda_item)
                      .where("meetings.starts_at > ?", Time.current)
                      .order("meetings.starts_at ASC, meetings.id ASC, agenda_items.order_index ASC, topic_appearances.id ASC")
                      .uniq(&:meeting_id)

    @briefing = @topic.published_topic_briefing
    @briefing_withdrawn = TopicBriefing.where(topic_id: @topic.id).where.not(evidence_withdrawn_at: nil).exists?

    # Key decisions: all motions linked to this topic's agenda items
    @decisions = Motion.joins(agenda_item: :agenda_item_topics)
                       .where(agenda_item_topics: { topic_id: @topic.id })
                       .includes(:meeting, votes: :member)
                       .order("meetings.starts_at DESC")

    # Record enrichment: group appearances by date for fuzzy name matching in the view helper.
    # AI-generated factual_record "meeting" labels don't exactly match Meeting body_name
    # (date suffixes, separator differences, status annotations) — see enrich_record_entry.
    @record_meetings = @topic.topic_appearances
                             .includes(meeting: :meeting_summaries, agenda_item: [])
                             .group_by { |a| a.appeared_at.to_date.to_s }
    @cancelled_meetings = @record_meetings.values.flatten.map(&:meeting).uniq.select do |meeting|
      meeting.cancelled? && meeting.starts_at && meeting.starts_at >= 21.days.ago
    end

    # Coming Up fallback: most frequent committee for this topic
    @typical_committee = @topic.topic_appearances
                               .joins(:meeting)
                               .merge(Meeting.not_cancelled)
                               .group("meetings.body_name")
                               .order(Arel.sql("COUNT(*) DESC"))
                               .limit(1)
                               .pick("meetings.body_name")
  rescue ActiveRecord::RecordNotFound
    render_missing_record
  end

  private

  def load_meeting_matches
    matches = ResidentContent::MeetingSelection.search(@search_query) { |sources| @meeting_sources = sources }
    # An item on the agenda is more helpful than a later passing mention.
    direct = @meeting_sources.filter_map { |id, sources| id if sources.include?(:agenda_item) }
    if direct.any?
      matches = matches.reorder(Arel.sql("CASE WHEN meetings.id IN (?) THEN 0 ELSE 1 END", direct), starts_at: :desc, id: :desc)
    end
    # A fourth result means the full meeting search has more to offer.
    records = matches.limit(4).preload(agenda_items: :topics).to_a
    @matching_meetings = records.first(3)
    @more_meetings = records.size > 3
    @allowed_topic_ids = @search_results.first(2).map(&:id) if gated_for_visitor?
  end

  def build_meeting_refs(topic_ids)
    return {} if topic_ids.blank?

    TopicAppearance
      .joins(:meeting)
      .where(topic_id: topic_ids)
      .select("DISTINCT ON (topic_appearances.topic_id) topic_appearances.topic_id, meetings.id AS meeting_id, meetings.body_name, meetings.starts_at")
      .order(Arel.sql("topic_appearances.topic_id, meetings.starts_at DESC"))
      .each_with_object({}) do |row, h|
        meeting_name = helpers.clean_meeting_display(row.body_name).presence || "Meeting"

        h[row.topic_id] = {
          meeting_id: row.meeting_id,
          body_name: meeting_name,
          date: row.starts_at
        }
      end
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
