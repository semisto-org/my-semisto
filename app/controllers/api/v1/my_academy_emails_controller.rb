module Api
  module V1
    # v2 : l'onglet « E-mails » d'une session Academy (`GET /my/academy/sessions/:id/emails`),
    # jumeau de l'écran v1 `participant_lists/emails#index`, et un e-mail écrit aux
    # participant·es tel qu'il est parti (`GET /my/academy/sessions/:id/messages/:message_id`,
    # v1 `participant_lists/messages#show`).
    #
    # LA GARDE EST CELLE DE L'ÉCRAN v1 (`visible_recording!`) : scope `projecto`,
    # la liste OUVRABLE par la personne, une activité `academy`, outil éteint = 404.
    # Aucun grant : le coordinateur lit ce qui est parti par appartenance au projet.
    # LECTURE PURE. Les gestes ont déjà leur API : relancer un envoi en échec
    # (`POST /participant_lists/{id}/messages/{id}/retry`) et le rattrapage
    # (`POST /participants/{id}/catch_up_messages`).
    class MyAcademyEmailsController < TrainingToolController
      def show
        list = liste!
        render json: AcademySessionEmailsResource.call(::Academio::PageSession.new(list), scope: visible_recordings,
                                                       lecture: lecture?, user: Current.user)
      end

      def message
        list = liste!
        message = list.bucket.training_messages.includes(:author, recipients: { participant: :contact }).find(params[:message_id])
        render json: AcademySessionEmailsResource.message(::Academio::PageSession.new(list), message, lecture: lecture?)
      end

      private

      def liste!
        @liste ||= begin
          list = openable_recordings.where(recordable_type: "ParticipantList").find(params[:id])
          raise ActiveRecord::RecordNotFound unless list.bucket&.academy?
          raise ActiveRecord::RecordNotFound if Tool.disabled_kinds_for(Current.hub).include?(list.tool_kind)

          list
        end
      end

      def lecture? = !liste!.bucket.writable_by?(Current.user)
    end
  end
end
