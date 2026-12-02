module Api
  module V1
    # v2 : l'onglet « Réglages » d'une session Academy (`:id` = recording de la
    # ParticipantList), pour l'écran React `/app/academy/sessions/:id/reglages`,
    # jumeau de `TrainingsController#edit` (« Réglages de la formation »).
    #
    # LA GARDE EST CELLE DE L'ÉCRAN v1 : `accessible_projects` (l'appartenance au
    # projet), un projet `kind: academy` actif qui n'est pas un modèle, outil
    # éteint dans le hub = 404. Aucun grant `academio` (ISC-838). Les écritures
    # passent par les portes existantes : `PATCH /projects/:id` (nom, dates),
    # `PATCH /projects/:id/training` (le reste), `POST …/training/apply_template`,
    # et `PATCH …/training/trash` (« Supprimer la session », admins du hub).
    class MyAcademyReglagesController < TrainingToolController
      def show
        list = openable_recordings.where(recordable_type: "ParticipantList").find(params[:id])
        activity = list.bucket
        raise ActiveRecord::RecordNotFound unless activity&.academy?
        raise ActiveRecord::RecordNotFound if Tool.disabled_kinds_for(Current.hub).include?(list.tool_kind)
        raise ActiveRecord::RecordNotFound unless accessible_projects.active.where(kind: "academy", is_template: false).exists?(activity.id)

        admin = Current.user.memberships.find_by(hub_id: Current.hub.id)&.admin? ? true : false
        render json: AcademySessionReglagesResource.new(
          { page_session: ::Academio::PageSession.new(list), activity: activity, admin: admin, hub: Current.hub }
        ).serialize
      end
    end
  end
end
