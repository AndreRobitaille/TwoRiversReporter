class Member < ApplicationRecord
  TITLE_PATTERN = /^(Councilmember|Council\s+Rep(?:resentative)?|Alderman|Alderperson|Commissioner|Manager|Clerk|Mr\.|Ms\.|Mrs\.)\s+/i
  SUFFIX_PATTERN = /\s*\((?:via\s+(?:telephone|phone|zoom)|absent|excused)\)\s*$/i

  has_many :votes, dependent: :destroy
  has_many :committee_memberships, dependent: :destroy
  has_many :member_positions, dependent: :destroy
  has_many :council_service_periods, dependent: :destroy
  has_many :current_member_positions, -> { current }, class_name: "MemberPosition"
  has_many :meeting_attendances, dependent: :destroy
  has_many :member_aliases, dependent: :destroy
  has_many :first_civic_relationships, class_name: "CivicRelationship", foreign_key: :first_member_id,
    inverse_of: :first_member, dependent: :destroy
  has_many :second_civic_relationships, class_name: "CivicRelationship", foreign_key: :second_member_id,
    inverse_of: :second_member, dependent: :destroy
  has_many :campaign_statements, dependent: :nullify
  has_many :committees, through: :committee_memberships
  validates :name, presence: true, uniqueness: true

  def primary_current_position
    current_member_positions.min_by(&:display_priority)
  end

  def current_position_title
    primary_current_position&.title
  end

  def self.normalize_name(raw_name)
    raw_name.to_s
            .gsub(TITLE_PATTERN, "")
            .gsub(SUFFIX_PATTERN, "")
            .strip
            .squish
  end

  # Resolve a raw name string to a Member record.
  # Follows normalize → exact match → alias → auto-alias → create pattern.
  def self.resolve(raw_name)
    return nil if raw_name.blank?

    normalized = normalize_name(raw_name)
    return nil if normalized.blank?

    # 1. Exact match on Member.name
    member = find_by(name: normalized)
    return member if member

    # 2. Match via alias
    alias_match = MemberAlias.find_by(name: normalized)
    return alias_match.member if alias_match

    # 3. Auto-alias last-name-only (single word) when unambiguous
    if normalized.split.size == 1
      candidates = where("name ILIKE ?", "% #{sanitize_sql_like(normalized)}")
      if candidates.count == 1
        member = candidates.first
        MemberAlias.find_or_create_by!(member: member, name: normalized)
        return member
      end
    end

    # 4. Create new member (find_or_create handles concurrent job races)
    find_or_create_by!(name: normalized)
  rescue ActiveRecord::RecordNotUnique
    find_by!(name: normalized)
  end

  # Merge this member into the target, moving all associations and creating
  # an alias from the source name. Destroys self when complete.
  def merge_into!(target)
    raise ArgumentError, "Cannot merge member into itself" if target.id == id

    ActiveRecord::Base.transaction do
      reload
      # Only identical evidence may be deduplicated. A person merge does not
      # decide which conflicting vote or attendance record is correct.
      votes.each do |vote|
        if (duplicate = Vote.find_by(member_id: target.id, motion_id: vote.motion_id))
          unless duplicate.attributes.slice("value", "evidence_basis") == vote.attributes.slice("value", "evidence_basis")
            raise ArgumentError, "Conflicting votes for motion #{vote.motion_id}; resolve the records before merging."
          end
          vote.destroy!
        else
          vote.update!(member_id: target.id)
        end
      end

      meeting_attendances.each do |attendance|
        if (duplicate = MeetingAttendance.find_by(member_id: target.id, meeting_id: attendance.meeting_id))
          fields = %w[status attendee_type capacity board_statuses]
          unless duplicate.attributes.slice(*fields) == attendance.attributes.slice(*fields)
            raise ArgumentError, "Conflicting attendance for meeting #{attendance.meeting_id}; resolve the records before merging."
          end
          attendance.destroy!
        else
          attendance.update!(member_id: target.id)
        end
      end

      Motion.where(moved_by_id: id).update_all(moved_by_id: target.id)

      # Move committee memberships (skip duplicates by committee+ended_on)
      committee_memberships.each do |membership|
        if CommitteeMembership.exists?(member_id: target.id, committee_id: membership.committee_id, ended_on: membership.ended_on)
          membership.destroy!
        else
          membership.update!(member_id: target.id)
        end
      end

      # Move current and historical civic positions, avoiding duplicate terms.
      member_positions.each do |position|
        duplicate = MemberPosition.find_by(
          member_id: target.id,
          kind: position.kind,
          ended_on: position.ended_on
        )
        if duplicate
          position.destroy!
        else
          position.update!(member_id: target.id)
        end
      end

      # Preserve campaign evidence and its original source attribution.
      campaign_statements.update_all(member_id: target.id)

      # Conflicting period keys fail validation and roll back the merge rather
      # than silently discarding a sourced service history.
      council_service_periods.each do |period|
        unless period.update(member: target)
          raise ArgumentError, "Council service dates could not be merged: #{period.errors.full_messages.to_sentence}"
        end
      end

      CivicRelationship.for_member(self).each do |relationship|
        peer = relationship.other_member(self)
        if peer == target
          raise ArgumentError, "Resolve the existing civic relationship before merging the two people."
        end

        first, second = [ target, peer ].sort_by(&:id)
        duplicate = CivicRelationship.find_by(first_member: first, second_member: second)
        if duplicate && (duplicate.kind != relationship.kind || conflicting_context?(duplicate, relationship))
          raise ArgumentError, "Conflicting civic relationships for #{peer.name}; resolve them before merging."
        elsif duplicate
          duplicate.update!(sources: relationship.sources.merge(duplicate.sources),
            context: duplicate.context.presence || relationship.context,
            published: duplicate.published? && relationship.published?)
          relationship.destroy!
        else
          relationship.update!(first_member: first, second_member: second)
        end
      end

      # Move aliases to target (skip if name already taken)
      member_aliases.each do |member_alias|
        if MemberAlias.exists?(name: member_alias.name, member_id: target.id)
          member_alias.destroy!
        else
          member_alias.update!(member_id: target.id)
        end
      end

      # Create alias from source name
      MemberAlias.find_or_create_by!(member: target, name: name)

      # Reload to clear cached associations before destroy (prevents
      # dependent: :destroy from cascading onto already-moved records)
      reload
      destroy!
    end
  end

  private

  def conflicting_context?(first, second)
    first.context.present? && second.context.present? && first.context != second.context
  end
end
