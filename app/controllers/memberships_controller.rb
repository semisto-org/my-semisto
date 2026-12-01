class MembershipsController < ApplicationController
  before_action :require_hub

  # Self-leave the active hub (#30, Basecamp art. 1184). A member removes their
  # OWN membership; the last admin can't (model guard + the check below). Their
  # global User account and every recording they created are preserved.
  def destroy
    membership = current_hub.memberships.find_by!(user: Current.user)
    if membership.leave!
      session[:hub_id] = nil # active hub is gone; next request re-resolves
      redirect_to hubs_path, notice: t("flash.memberships.left")
    else
      redirect_to root_path, alert: t("flash.memberships.last_admin")
    end
  end
end
