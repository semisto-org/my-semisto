# ISC-44 "Shhh" — the current user mutes/unmutes another person's notifications.
class MutesController < ApplicationController
  before_action :require_hub

  def create
    muted = current_hub.users.find(params[:muted_id])
    Current.user.mutes.find_or_create_by!(muted: muted) unless muted == Current.user
    redirect_back fallback_location: root_path, notice: t("flash.mutes.muted", name: muted.display_name)
  end

  def destroy
    Current.user.mutes.where(muted_id: params[:id]).destroy_all
    redirect_back fallback_location: root_path, notice: t("flash.mutes.unmuted")
  end
end
