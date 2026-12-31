module Api
  module V1
    # v2 : le « Prix » d'une session Academy (`:id` = recording de la
    # ParticipantList), pour l'écran React `/app/academy/sessions/:id/pricing`,
    # jumeau de la section « Prix » de `TrainingsController#edit`.
    #
    # LA GARDE EST CELLE DE L'ÉCRAN v1 (celle de l'onglet « Réglages ») :
    # `accessible_projects`, un projet `kind: academy` actif qui n'est pas un
    # modèle, outil éteint dans le hub = 404, aucun grant `academio` (ISC-838).
    # Qui ne fait que lire la session n'y entre pas, comme en v1. Les écritures
    # passent par les portes existantes : `PATCH /projects/:id/training` (prix de
    # base, acompte, TVA, intitulé), `POST /participant_lists/:id/participant_categories`,
    # `PATCH` et `DELETE /participant_categories/:id`, et les packs sous
    # `/participant_lists/:id/training_packs` (créer, corriger, supprimer, sélections),
    # et le calcul sous `/projects/:id/training/price_estimate` (enregistrer,
    # appliquer, repartir du modèle).
    class MyAcademyPriceController < TrainingToolController
      def show
        list = openable_recordings.where(recordable_type: "ParticipantList").find(params[:id])
        activity = list.bucket
        raise ActiveRecord::RecordNotFound unless activity&.academy?
        raise ActiveRecord::RecordNotFound if Tool.disabled_kinds_for(Current.hub).include?(list.tool_kind)
        raise ActiveRecord::RecordNotFound unless accessible_projects.active.where(kind: "academy", is_template: false).exists?(activity.id)

        render json: AcademySessionPriceResource.new(
          { page_session: ::Academio::PageSession.new(list), list: list, activity: activity }
        ).serialize
      end
    end
  end
end
