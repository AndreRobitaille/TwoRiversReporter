class Meeting < ApplicationRecord
  has_many :meeting_documents, dependent: :destroy
  has_many :agenda_items, dependent: :destroy
  has_many :topics, -> { distinct }, through: :agenda_items
  has_many :meeting_summaries, dependent: :destroy
  has_many :topic_summaries, dependent: :destroy
  has_many :generated_images, as: :imageable, dependent: :destroy
  has_many :motions, dependent: :destroy
  has_many :meeting_attendances, dependent: :destroy
  has_many :knowledge_sources, dependent: :nullify
  belongs_to :committee, optional: true
  belongs_to :superseded_by, class_name: "Meeting", optional: true
  belongs_to :minutes_publication, optional: true
  has_many :minutes_extractions, dependent: :nullify
  has_many :minutes_publications, dependent: :nullify
  has_many :council_decisions, dependent: :nullify

  validates :detail_page_url, presence: true
  validate :retain_council_budget_requirement

  scope :current_notices, -> { where(superseded_by_id: nil) }
  # Calendar lists retain cancellations. Prospective reporting must not use them.
  scope :not_cancelled, -> {
    current_notices.where("meetings.status IS DISTINCT FROM 'cancelled' AND COALESCE(meetings.body_name, '') !~* ?",
      '\m(cancelled|canceled|no quorum)\M')
  }
  scope :upcoming, -> { current_notices.where("starts_at > ?", Time.current).order(starts_at: :asc) }
  scope :recent, -> { current_notices.where("starts_at <= ?", Time.current).order(starts_at: :desc) }
  scope :in_window, ->(from, to) { where(starts_at: from..to) }

  def self.normalized_body_name(name)
    name.to_s
      .downcase
      .sub(/\b(cancelled|canceled|no quorum)\b.*\z/, " ")
      .gsub(/\bmeeting\b/, " ")
      .gsub(/[^a-z0-9]+/, " ")
      .squish
  end

  def duplicate_identity_key
    return [ :undated, id ] unless starts_at

    [ starts_at, identity_group ]
  end

  def identity_group
    committee_id ? [ :committee, committee_id ] : [ :body, self.class.normalized_body_name(body_name) ]
  end

  def same_city_event?(url, time, group)
    url.start_with?("https://www.two-rivers.org/") && detail_page_url == url &&
      starts_at&.to_date == time.to_date && identity_group == group
  end

  def cancelled?
    status == "cancelled" || body_name.to_s.match?(/\b(cancelled|canceled|no quorum)\b/i)
  end

  def cancellation_notice
    return unless cancelled?

    body_name.to_s.match?(/\bno quorum\b/i) ? "Meeting canceled — no quorum." : "Meeting canceled."
  end

  def identity_matches
    return superseded_by.identity_matches if superseded_by_id
    return self.class.where(id: id) if starts_at.nil?

    candidates = self.class.current_notices.where(starts_at: starts_at)
    return candidates.where(committee_id: committee_id) if committee_id

    candidates.where(committee_id: nil).select { |meeting| meeting.duplicate_identity_key == duplicate_identity_key }
  end

  def self.preferred_duplicate(meetings)
    meetings.max_by do |meeting|
      has_content = meeting.meeting_documents.any? || meeting.meeting_summaries.any?
      [ meeting.cancelled? ? 1 : 0, has_content ? 1 : 0, -meeting.id ]
    end
  end

  def latest_document(document_type)
    latest_documents(document_type).first
  end

  def latest_documents(*document_types)
    types = Array(document_types).flatten
    return [] if types.empty?

    docs = association(:meeting_documents).loaded? ? meeting_documents.to_a : meeting_documents.where(document_type: types).to_a

    types.filter_map do |type|
      docs
        .select { |document| document.document_type == type }
        .max_by { |document| [ document.created_at || Time.at(0), document.id || 0 ] }
    end
  end

  def current_generated_image(surface = :feature)
    generated_images.usable_for(surface).first
  end

  MONTH_NAMES = {
    "january" => 1, "jan" => 1, "february" => 2, "feb" => 2,
    "march" => 3, "mar" => 3, "april" => 4, "apr" => 4,
    "may" => 5, "june" => 6, "jun" => 6,
    "july" => 7, "jul" => 7, "august" => 8, "aug" => 8,
    "september" => 9, "sep" => 9, "october" => 10, "oct" => 10,
    "november" => 11, "nov" => 11, "december" => 12, "dec" => 12
  }.freeze

  def processing_state
    super || {}
  end

  def processing_marker_set?(marker)
    processing_state[marker.to_s] == true
  end

  def meeting_page_parsed?
    processing_marker_set?(:meeting_page_parsed_at) || meeting_page_parsed_at.present?
  end

  EXTRACTION_PROCESSING_MARKERS = %w[topics_extracted_at votes_extracted_at committee_members_extracted_at].freeze

  def set_processing_marker!(marker, timestamp = Time.current)
    with_lock do
      # Repeated page checks must not look like content changes. Extractions
      # can replace child records even when their completion flag stays true.
      next if processing_stamp_current?(marker)

      state = processing_state.deep_dup
      state[marker.to_s] = true
      updates = { processing_state: state }

      if marker.to_s == "meeting_page_parsed_at"
        updates[:meeting_page_parsed_at] = timestamp
      end
      updates[:updated_at] = timestamp if EXTRACTION_PROCESSING_MARKERS.include?(marker.to_s)

      update!(updates)
    end
  end

  def clear_processing_marker!(marker)
    with_lock do
      state = processing_state.deep_dup
      state[marker.to_s] = false
      updates = { processing_state: state }

      if marker.to_s == "meeting_page_parsed_at"
        updates[:meeting_page_parsed_at] = nil
      end

      update!(updates)
    end
  end

  alias_method :mark_processing!, :set_processing_marker!
  alias_method :clear_processing!, :clear_processing_marker!
  alias_method :mark_processing_state!, :set_processing_marker!
  alias_method :clear_processing_state!, :clear_processing_marker!

  def self.search_multi(query, public_topics_only: false)
    return none if query.blank?

    terms = query.strip.downcase

    # 1. Date detection — extract month/year from query
    date_scope = parse_date_filter(terms)

    # 2. Body name match
    body_matches = where("LOWER(body_name) LIKE ?", "%#{sanitize_sql_like(terms)}%")

    # 3. Topic name match
    topic_matches = joins(agenda_items: :topics)
      .where("LOWER(topics.name) LIKE ?", "%#{sanitize_sql_like(terms)}%")
      .distinct
    topic_matches = topic_matches.merge(Topic.publicly_visible) if public_topics_only

    # 4. Document full-text match
    doc_ids = MeetingDocument.search(query).pluck(:meeting_id)
    doc_matches = doc_ids.any? ? where(id: doc_ids) : none

    # Union all sources
    combined_ids = (body_matches.pluck(:id) +
                    topic_matches.pluck(:id) +
                    doc_matches.pluck(:id) +
                    (date_scope ? date_scope.pluck(:id) : [])
                   ).uniq

    where(id: combined_ids)
      .includes(:committee, :meeting_documents, :meeting_summaries, agenda_items: :topics)
      .order(starts_at: :desc)
  end

  def self.parse_date_filter(terms)
    month = nil
    year = nil

    MONTH_NAMES.each do |name, num|
      if terms.include?(name)
        month = num
        break
      end
    end

    year = $1.to_i if terms =~ /\b(20\d{2})\b/

    return nil unless month || year

    if month && year
      start_date = Date.new(year, month, 1)
      where(starts_at: start_date.beginning_of_day..start_date.end_of_month.end_of_day)
    elsif year
      start_date = Date.new(year, 1, 1)
      where(starts_at: start_date.beginning_of_day..start_date.end_of_year.end_of_day)
    elsif month
      where("EXTRACT(MONTH FROM starts_at) = ?", month)
    end
  end

  private_class_method :parse_date_filter

  private def retain_council_budget_requirement
    if persisted? && council_ai_budget_required_in_database && will_save_change_to_council_ai_budget_required?
      errors.add(:council_ai_budget_required, "cannot bypass a required council budget")
    end
  end

  private def processing_stamp_current?(marker)
    marker.to_s == "meeting_page_parsed_at" && processing_marker_set?(marker) && meeting_page_parsed_at.present?
  end

  def document_status
    # Avoid N+1 queries if loaded, otherwise load
    docs = association(:meeting_documents).loaded? ? meeting_documents : meeting_documents.load

    if docs.any? { |d| d.document_type == "minutes_pdf" }
      :minutes
    elsif docs.any? { |d| d.document_type == "packet_pdf" }
      :packet
    elsif docs.any? { |d| d.document_type == "transcript" }
      :transcript
    elsif docs.any? { |d| d.document_type == "agenda_pdf" }
      :agenda
    else
      :none
    end
  end
end
