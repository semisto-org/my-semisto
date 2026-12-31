module MySemisto
  # ISC-269 — édition du lien d'album photo d'une SESSION par un FORMATEUR. Droit
  # d'upload requis (accès accordé ET non inscrit) → sinon 404 opaque. La session
  # doit être une session de CETTE activité (sinon 404, pas de fuite cross-activité).
  # Blanc = efface le lien (AC-6) ; un lien non-URL échoue la validation (AC-7).
  class PhotoAlbumsController < BaseController
    before_action :require_asbl_member!
    def update
      activity = accessible_activity
      rights = MySemisto::ActivityRights.for(current_member, activity)
      return head(:not_found) unless rights.can_upload?

      recording = Recording.active.find_by(
        recordable_type: "ScheduleEntry", bucket_id: activity.id, recordable_id: params[:session_id]
      )
      return head(:not_found) if recording.nil?

      session = recording.recordable
      url = params[:photo_album_url].to_s.strip

      if session.update(photo_album_url: url.presence)
        redirect_to record_path(activity), notice: t("my_semisto.academy.album_form.saved")
      else
        redirect_to record_path(activity), alert: t("my_semisto.academy.album_form.invalid")
      end
    end

    private

    def accessible_activity
      MySemisto::AccessibleActivities.for(current_member).find(params[:activity_id]) or
        raise ActiveRecord::RecordNotFound
    end

    # Le geste part de la fiche OU de l'Espace formateur : un formateur non
    # inscrit (ou `from=trainer`) revient à l'Espace formateur.
    def record_path(activity)
      if params[:from] == "trainer" || MySemisto::ActivityRights.for(current_member, activity).trainer_only?
        my_semisto_path("/trainer/#{activity.id}")
      else
        my_semisto_path("/academy/#{activity.id}")
      end
    end
  end
end
