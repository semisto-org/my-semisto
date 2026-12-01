# Authenticated management of a recording's public link (Basecamp art. 1098):
# create one (with the "include comments?" choice), then deactivate/reactivate
# it. The public *viewer* lives in Public::RecordingsController (no auth).
#
# The target recording is always resolved through visible_recordings,
# so a member can only mint/toggle links for recordings inside their own hub —
# no cross-hub leak.
class PublicLinksController < ApplicationController
  include RecordingRouting
  before_action :require_hub
  before_action :set_recording, only: :create
  before_action :set_public_link, only: %i[update]

  def create
    # Le geste (lien repris ou créé, activé, case « commentaires » jamais nil)
    # vit au modèle (`PublicLink.publish!`), que l'API appelle aussi.
    @public_link = PublicLink.publish!(@recording, creator: Current.user, include_comments: params[:include_comments])
    redirect_back fallback_location: recording_redirect_path(@recording),
                  notice: t("flash.public_links.created")
  end

  def update
    if ActiveModel::Type::Boolean.new.cast(params[:active])
      @public_link.reactivate!
      notice = t("flash.public_links.reactivated")
    else
      @public_link.deactivate!
      notice = t("flash.public_links.deactivated")
    end
    redirect_back fallback_location: recording_redirect_path(@public_link.recording),
                  notice: notice
  end

  private

  def set_recording
    @recording = visible_recordings.active.find(params[:recording_id])
  end

  # Scope the link itself through the hub: load by id, then assert its recording
  # belongs to the current hub. Prevents toggling another hub's link by guessing an id.
  def set_public_link
    @public_link = PublicLink.find(params[:id])
    unless visible_recordings.exists?(id: @public_link.recording_id)
      raise ActiveRecord::RecordNotFound
    end
  end
end
