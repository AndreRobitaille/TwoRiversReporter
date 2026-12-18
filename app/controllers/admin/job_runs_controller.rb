class Admin::JobRunsController < Admin::BaseController
  JOB_TYPES = {
    # Meeting-scoped
    "extract_topics" => { job: ExtractTopicsJob, scope: :meeting, name: "Extract Topics" },
    "extract_votes" => { job: ExtractVotesJob, scope: :meeting, name: "Extract Votes" },
    "extract_committee_members" => { job: ExtractCommitteeMembersJob, scope: :meeting, name: "Extract Committee Members" },
    "summarize_meeting" => { job: SummarizeMeetingJob, scope: :meeting, name: "Summarize Meeting" },
    "generate_meeting_image" => { job: GeneratedImages::GenerateForMeetingJob, scope: :meeting, name: "Meeting Image" },
    # Topic-scoped
    "generate_topic_briefing" => { job: Topics::GenerateTopicBriefingJob, scope: :topic_briefing, name: "Topic Briefing" },
    "generate_description" => { job: Topics::GenerateDescriptionJob, scope: :topic, name: "Topic Description" },
    "generate_topic_image" => { job: GeneratedImages::GenerateForTopicJob, scope: :topic, name: "Topic Image" },
    # No-target
    "auto_triage" => { job: Topics::AutoTriageJob, scope: :none, name: "Topic Triage" },
    "discover_meetings" => { job: Scrapers::FullPipelineRefreshJob, scope: :none, name: "Scrape City Website (discover + process)" }
  }.freeze

  def index
    @job_types = JOB_TYPES
    @committees = Committee.active.order(:name)
  end

  def create
    job_type = params[:job_type]
    config = JOB_TYPES[job_type]

    unless config
      redirect_to admin_job_runs_path, alert: "Unknown job type."
      return
    end

    targets = resolve_targets(config, params)
    if config[:scope] == :topic_briefing && targets.empty?
      redirect_to admin_job_runs_path, alert: "No topic briefings queued. The selected topics have no eligible meeting with a linked agenda item."
      return
    end
    enqueue_jobs(config, targets)

    count = targets&.size || 1
    redirect_to admin_job_runs_path, notice: "Enqueued #{count} #{config[:name]} #{'job'.pluralize(count)}."
  end

  def count
    config = JOB_TYPES[params[:job_type]]
    return render json: { count: 0 } unless config

    targets = resolve_targets(config, params)
    render json: { count: targets&.size || 1 }
  end

  private

  def resolve_targets(config, params)
    case config[:scope]
    when :meeting
      scope = Meeting.all
      scope = scope.where(starts_at: params[:date_from]..params[:date_to]) if params[:date_from].present? && params[:date_to].present?
      scope = scope.where(committee_id: params[:committee_id]) if params[:committee_id].present?
      scope.to_a
    when :topic, :topic_briefing
      topics = params[:topic_ids].present? ? Topic.where(id: params[:topic_ids]) : Topic.approved
      config[:scope] == :topic_briefing ? config[:job].rerun_targets(topics) : topics.to_a
    when :none
      nil
    end
  end

  def enqueue_jobs(config, targets)
    case config[:scope]
    when :meeting
      targets.each { |meeting| config[:job].perform_later(meeting.id) }
    when :topic_briefing
      targets.each { |target| config[:job].perform_later(**target) }
    when :topic
      if config[:job] == GeneratedImages::GenerateForTopicJob
        targets.each { |topic| config[:job].perform_later(topic.id, force: true) }
      else
        targets.each { |topic| config[:job].perform_later(topic.id) }
      end
    when :none
      config[:job].perform_later
    end
  end
end
