class CivicRelationship < ApplicationRecord
  KINDS = %w[spouse former_spouse].freeze

  belongs_to :first_member, class_name: "Member"
  belongs_to :second_member, class_name: "Member"

  scope :for_member, ->(member) { where(first_member: member).or(where(second_member: member)) }
  scope :published, -> { where(published: true) }

  before_validation :order_members
  validates :kind, inclusion: { in: KINDS }
  validates :first_member_id, uniqueness: { scope: :second_member_id }
  validate :distinct_members_and_valid_sources

  def other_member(member)
    first_member_id == member.id ? second_member : first_member
  end

  def self.import_reviewed!(first, second, kind:, sources:, context: nil)
    ids = [ first.id, second.id ].sort
    find_or_create_by!(first_member_id: ids.first, second_member_id: ids.last) do |relationship|
      relationship.kind = kind
      relationship.sources = sources
      relationship.context = context
    end
  end

  private

  def order_members
    return if first_member_id.nil? || second_member_id.nil? || first_member_id <= second_member_id

    self.first_member, self.second_member = second_member, first_member
  end

  def distinct_members_and_valid_sources
    errors.add(:second_member, "must be a different person") if first_member_id == second_member_id
    return if sources.is_a?(Hash) && sources.all? { |label, url| label.present? && url.is_a?(String) && url.match?(%r{\Ahttps://[^\s/]+/\S*\z}) }

    errors.add(:sources, "must contain labels and HTTPS links")
  end
end
