module MySemisto
  # ISC-267 — dépôt/suppression de documents de formation par un FORMATEUR (accès
  # accordé ET non inscrit). Les droits sont résolus LIVE (MySemisto::ActivityRights) :
  # toute erreur d'accès en écriture = 404 OPAQUE (jamais 403), comme le reste du
  # portail. L'activité elle-même doit être accessible (sinon 404 dès la résolution).
  class DocumentsController < BaseController
    before_action :require_asbl_member!
    def create
      activity = accessible_activity
      rights = MySemisto::ActivityRights.for(current_member, activity)
      return head(:not_found) unless rights.can_upload?

      result = MySemisto::DocumentDeposit.call(
        activity: activity, member: current_member, uploader: rights.uploader_user,
        files: params[:files], session_id: params[:session_id], name: params[:name]
      )

      if result.ok?
        redirect_to record_path(activity), notice: t("my_semisto.academy.documents.added", count: result.count)
      else
        redirect_to record_path(activity), alert: result.error_message
      end
    end

    def destroy
      activity = accessible_activity
      rights = MySemisto::ActivityRights.for(current_member, activity)
      return head(:not_found) unless rights.can_upload?

      # Scoping par bucket : un document d'une AUTRE activité est introuvable ici → 404.
      recording = Recording.active.find_by(
        id: params[:id], recordable_type: "TrainingDocument", bucket_id: activity.id
      )
      return head(:not_found) if recording.nil?

      recording.trash! # soft-delete via la corbeille du spine (y c. docs « team », AC-23)
      redirect_to record_path(activity), notice: t("my_semisto.academy.documents.deleted")
    end

    private

    # L'activité si (et seulement si) elle est accessible au membre (inscrit OU
    # formateur) — nil sinon → 404 opaque.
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
