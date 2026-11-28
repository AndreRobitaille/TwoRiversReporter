module CanonicalRosters
  class CivicRosters
    def initialize(fetcher: HttpFetcher.new, dry_run: true, may_on: nil)
      @fetcher = fetcher
      @dry_run = dry_run
      @may_on = may_on
    end

    def call
      since = @may_on&.beginning_of_month
      return Synchronizer::Result.new(changes: []) if Minutes::VotingRecord.covered?(SchoolBoardSource::BODY, since: since)

      source = @may_on ? SchoolBoardMaySource.new(day: @may_on, fetcher: @fetcher) : SchoolBoardSource.new(fetcher: @fetcher)
      snapshot = source.call
      verified_at = @may_on ? source.meeting_on.in_time_zone : Time.current
      result = nil
      ActiveRecord::Base.transaction(requires_new: true) do
        Committee.find_or_create_by!(name: SchoolBoardSource::BODY) do |school_board|
          school_board.committee_type = "external"
          school_board.status = "active"
        end
        result = Synchronizer.new(snapshots: [ snapshot ], dry_run: false, verified_at: verified_at).call
        raise ActiveRecord::Rollback if @dry_run
      end
      result
    end
  end
end
