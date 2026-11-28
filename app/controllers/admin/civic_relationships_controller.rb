module Admin
  class CivicRelationshipsController < BaseController
    before_action :set_member
    before_action :set_relationship, only: %i[edit update]

    def new
      @relationship = CivicRelationship.new(kind: "spouse")
      load_form
    end

    def edit
      load_form
    end

    def create
      @relationship = CivicRelationship.new(first_member: @member)
      save_relationship(:new)
    end

    def update
      save_relationship(:edit)
    end

    private

    def set_member
      @member = Member.find(params[:admin_member_id])
    end

    def set_relationship
      @relationship = CivicRelationship.for_member(@member).find(params[:id])
    end

    def load_form
      @other_members = Member.where.not(id: @member.id).order(:name) if @relationship.new_record?
      @source_rows ||= @relationship.sources.to_a
    end

    def save_relationship(template)
      attributes = params.require(:civic_relationship).permit(:related_member_id, :kind, :context, :published,
        source_rows: %i[label url])
      @related_member_id = attributes[:related_member_id]
      if @relationship.new_record?
        @relationship.second_member = Member.where.not(id: @member.id).find_by(id: @related_member_id)
      end
      @source_rows = attributes.fetch(:source_rows, {}).values.map do |row|
        [ row[:label].to_s.strip, row[:url].to_s.strip ]
      end.reject { |label, url| label.blank? && url.blank? }
      if attributes.key?(:source_rows)
        @relationship.sources = @source_rows.to_h
      else
        @source_rows = @relationship.sources.to_a
      end
      @relationship.assign_attributes(attributes.slice(:kind, :context, :published))

      saved = CivicRelationship.transaction do
        next false unless valid_source_labels? && @relationship.save

        AuditEvent.record!(actor: Current.user, action: "civic_relationship.#{template == :new ? 'create' : 'update'}",
          subject: @relationship, label: @member.name, request: request,
          metadata: { other_member_id: @relationship.other_member(@member).id, kind: @relationship.kind,
            published: @relationship.published? })
      end
      if saved
        redirect_to admin_member_path(@member, anchor: "local-ties"), notice: "Local tie saved.", status: :see_other
      else
        invalid_form(template)
      end
    rescue ActiveRecord::RecordNotUnique
      @relationship.errors.add(:base, "This local tie already exists.")
      invalid_form(template)
    end

    def valid_source_labels?
      return true if @source_rows.map(&:first).uniq.size == @source_rows.size

      @relationship.errors.add(:base, "Give each source a different label.")
      false
    end

    def invalid_form(template)
      if @relationship.errors.of_kind?(:first_member_id, :taken)
        @relationship.errors.delete(:first_member_id)
        @relationship.errors.add(:base, "This local tie already exists.")
      elsif @relationship.errors[:second_member].present?
        @relationship.errors.delete(:second_member)
        @relationship.errors.add(:base, "Choose a different member for this local tie.")
      end
      load_form
      render template, status: :unprocessable_entity
    end
  end
end
