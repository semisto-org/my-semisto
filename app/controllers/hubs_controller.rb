class HubsController < ApplicationController
  # List the hubs the current user belongs to (hub picker).
  def index
    @hubs = Current.user.hubs.order(:name)
  end

  # Switch the active hub. Only hubs the user is a member of are accepted
  # (membership lookup = isolation guard).
  def switch
    membership = Current.user.memberships.find_by(hub_id: params[:id])
    session[:hub_id] = membership.hub_id if membership
    redirect_to root_path
  end
end
