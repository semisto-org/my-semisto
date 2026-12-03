module Api
  module V1
    # v2 : la sous-page « Réponses à la question » d'une session Academy
    # (`/app/academy/sessions/:id/reponses`), jumelle de l'écran v1
    # `participant_lists/answers#show` (`ParticipantLists::AnswersController`).
    #
    # LECTURE PURE : la question libre du formulaire d'inscription (réglée sur le
    # type d'activité) et, pour chaque inscrit·e non annulé·e, sa réponse.
    # L'export CSV reste la porte v1 (`/participant_lists/:id/answers.csv`), que
    # l'écran lie tel quel.
    #
    # LA GARDE EST CELLE DE L'ÉCRAN v1 (`visible_recording!`) : scope `projecto`,
    # la liste OUVRABLE, une activité `academy`, outil Formation éteint = 404.
    # Aucun grant ; seul le lien « Modifier la question » demande `academio`.
    class MyAcademySessionAnswersController < TrainingToolController
      def show
        list = openable_recordings.where(recordable_type: "ParticipantList").find(params[:id])
        raise ActiveRecord::RecordNotFound unless list.bucket&.academy?
        raise ActiveRecord::RecordNotFound if Tool.disabled_kinds_for(Current.hub).include?(list.tool_kind)

        render json: AcademySessionReponsesResource.call(::Academio::PageSession.new(list), user: Current.user)
      end
    end
  end
end
