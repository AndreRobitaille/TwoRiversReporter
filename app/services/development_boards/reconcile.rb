module DevelopmentBoards
  class Reconcile
    REVIEWS = YAML.safe_load_file(Rails.root.join("config/development_board_minutes.yml")).freeze

    def self.call(meeting)
      return unless DevelopmentBoards.joint?(meeting.body_name)
      meeting.with_lock("FOR NO KEY UPDATE") do
        new(meeting).call
      end
    end

    def initialize(meeting)
      @meeting = meeting
      @boards = Committee.where(name: NAMES.values).index_by(&:name)
      @document = meeting.latest_document("minutes_pdf") || meeting.latest_document("minutes_html")
      if @document && @document.source_versions.exists? && @document.current_text_version&.extracted_text != @document.extracted_text
        @document = nil
      end
      @codes = @boards.values.to_h { |board| [ board.id, NAMES.key(board.name) ] }
      @minutes = Minutes.new(@document&.extracted_text)
      @attendances = meeting.meeting_attendances.voting_members.includes(member: :member_aliases).to_a
    end

    def call
      items = @meeting.agenda_items.includes(:parent).to_a
      items.each do |item|
        code = Minutes.heading(item.title) || Minutes.heading(item.parent&.title)
        store(item, acting_committee_id: board_id(code))
      end
      @attendances.each do |row|
        statuses = @minutes.attendance(row.member.name, row.member.member_aliases.map(&:name))
        store(row, board_statuses: statuses)
      end
      motions = @meeting.motions.includes(:decision_observation, :agenda_item).to_a
      motions.each do |motion|
        code, mover = @minutes.motion_context(motion)
        reviewed = reviewed_motion(motion, motions)
        owner = if reviewed
          board_id(reviewed.fetch("board"))
        else
          code ? board_id(code) : motion.agenda_item&.acting_committee_id
        end
        person = named_participant(reviewed&.fetch("mover", nil) || mover)
        store(motion, acting_committee_id: owner, moved_by_id: person&.id)
        reconcile_absences(motion, owner)
      end
    end

    private

    # Previous projections used the combined attendance list for both boards.
    # Preserve every recorded ballot. Regenerate only inferred absences.
    def reconcile_absences(motion, owner)
      code = @codes[owner]
      absent = @attendances.select { |row| row.board_statuses[code].in?(%w[absent excused]) }.map(&:member_id)
      ballots = motion.votes.where.not(evidence_basis: "attendance_derived")
      eligible = if ballots.where.not(value: "absent").exists?
        absent - ballots.pluck(:member_id)
      else
        []
      end
      derived = motion.votes.where(evidence_basis: "attendance_derived")
      derived.where.not(member_id: eligible).delete_all
      (eligible - derived.pluck(:member_id)).each do |id|
        motion.votes.create!(member_id: id, value: "absent", evidence_basis: "attendance_derived")
      end
    end

    def board_id(code)
      @boards[NAMES[code]]&.id
    end

    def named_participant(name)
      return if name.blank?
      people = @attendances.map(&:member).select do |person|
        [ person.name, person.name.split.last, *person.member_aliases.map(&:name) ].any? { |known| known.casecmp?(name) }
      end
      people.sole if people.one?
    end

    def reviewed_motion(motion, motions)
      return unless @document&.extracted_text.present?
      @reviews ||= begin
        source = REVIEWS[File.basename(@document.source_url.to_s)]
        source && source["sha256"] == Digest::SHA256.hexdigest(@document.extracted_text) ? source.fetch("motions") : []
      end
      @reviews.find do |row|
        prefix = row.fetch("starts_with")
        motion.description.to_s.start_with?(prefix) && motions.one? { |item| item.description.to_s.start_with?(prefix) }
      end
    end

    def store(record, attributes)
      record.update_columns(attributes) unless attributes.all? { |key, value| record.public_send(key) == value }
    end
  end
end
