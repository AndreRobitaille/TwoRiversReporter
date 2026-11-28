class RefreshSchoolBoardRolesJob < ApplicationJob
  queue_as :default

  def perform
    day = (enqueued_at || Time.current).in_time_zone("America/Chicago").to_date
    CanonicalRosters::CivicRosters.new(may_on: day, dry_run: false).call
  rescue CanonicalRosters::Parser::Error, CanonicalRosters::HttpFetcher::Error, Net::OpenTimeout, Net::ReadTimeout => error
    Rails.logger.warn("School Board May check kept existing service records: #{error.message}")
  end
end
