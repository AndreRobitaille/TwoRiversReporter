class CommunityOrganizationsController < ApplicationController
  allow_unauthenticated_access only: :show

  def show
    @organization = ResidentContent::CommunityOrganizations::PROFILES[params[:slug]]
    render_missing_record unless @organization
  end
end
