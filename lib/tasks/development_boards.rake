namespace :committees do
  desc "Attribute joint BIDC/CDA records from saved agendas and minutes"
  task reconcile_development_boards: :environment do
    meetings = DevelopmentBoards.joint_meetings
    meetings.find_each { |meeting| DevelopmentBoards::Reconcile.call(meeting) }
    DevelopmentBoards::NAMES.each_value do |name|
      other = (DevelopmentBoards::NAMES.values - [ name ]).sole
      board = Committee.find_by(name: name)
      old = "Same membership as the #{other}. Meets at the same time."
      if board&.description.to_s.start_with?(old)
        board.update!(description: board.description.sub(old, "Holds joint meetings with the #{other}. Each board has its own roster and decisions."))
      end
    end
    DevelopmentBoards.reconcile_rosters
    puts "Reconciled #{meetings.count} joint meeting listings."
  end
end
