namespace :meetings do
  desc "Clean obvious duplicate meetings in the meetings page window (DRY_RUN=true by default)"
  task cleanup_window_duplicates: :environment do
    dry_run = ENV.fetch("DRY_RUN", "true") != "false"
    report = Meetings::WindowDuplicateCleanup.call(dry_run: dry_run)

    puts dry_run ? "DRY RUN — no meetings deleted" : "Deleted duplicate meetings"
    puts "Kept meeting ids: #{report[:kept_ids].join(', ')}"
    puts "Deleted meeting ids: #{report[:deleted_ids].join(', ')}"
    puts "Skipped duplicate groups: #{report[:skipped_groups].map { |ids| ids.join('/') }.join(', ')}"
  end
end

namespace :meetings do
  desc "Preview a reviewed meeting notice replacement or cancellation. Set APPLY=true to save."
  task reconcile_notices: :environment do
    options = %w[superseded_id canonical_id cancelled_id].filter_map do |key|
      [ key.to_sym, Integer(ENV.fetch(key.upcase)) ] if ENV[key.upcase].present?
    end.to_h
    abort "Specify SUPERSEDED_ID and CANONICAL_ID, or CANCELLED_ID" if options.empty?
    dry_run = ENV["APPLY"] != "true"
    puts JSON.pretty_generate(dry_run: dry_run, changes: Meetings::ReconcileNotices.call(**options, dry_run: dry_run))
  end
end
