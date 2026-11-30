class AddMoreLegacyWordpressRedirects < ActiveRecord::Migration[8.1]
  # Former WordPress post and category paths. Redirect normalizes trailing
  # slashes and fragments, so one row covers each path. find_or_create leaves
  # an administrator edit in place.
  PATHS = {
    "/are-we-working-on-the-right-things" => "/committees/city-council",
    "/category/city-council-meeting" => "/committees/city-council",
    "/category/city-council" => "/committees/city-council",
    "/category" => "/committees",
    "/weekly-recap-feb-2-2025" => "/meetings",
    "/airbnb-council-work-session-feb-24-2025" => "/committees/city-council",
    "/should-threats-and-guesses-shape-two-rivers-future" => "/committees/city-council",
    "/city-council-meeting-mar-3-2025" => "/committees/city-council",
    "/city-council-meeting-dec-15-2024" => "/committees/city-council",
    "/another-city-manager-yes-man" => "/committees/city-council",
    "/league-of-women-voters-candidate-forum-2025" => "/committees/city-council",
    "/what-to-expect-at-town-halls" => "/meetings",
    "/should-city-leaders-let-developers-ignore-deadlines" => "/committees/city-council"
  }.freeze

  def up
    PATHS.each do |source_path, destination|
      Redirect.find_or_create_by!(source_path: source_path) do |redirect|
        redirect.destination = destination
        redirect.status_code = 301
      end
    end
  end

  def down
    raise ActiveRecord::IrreversibleMigration,
      "Redirects may predate this migration or have administrator edits; remove reviewed rows explicitly instead"
  end
end
