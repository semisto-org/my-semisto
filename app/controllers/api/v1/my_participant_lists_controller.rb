module Api
  module V1
    # v2 : la liste d'un outil Participants posé sur un projet qui n'est PAS une session Academy, et la fiche d'une de ses
    # inscriptions (`GET /api/v1/my/participant_lists/:id` et `.../registrations/:registration_id`, `:id` = recording de la
    # ParticipantList), pour l'écran React `/app/projets/:projet/participants/:liste`. L'outil n'est plus installable
    # (`Tool::UNINSTALLABLE_KINDS`) ; ses inscriptions, tarifs et packs d'avant restent lisibles, avec les gestes de la v1.
    #
    # LA GARDE EST CELLE DE L'ÉCRAN v1 (`ParticipantListsController#show`, `ParticipantsController#edit`), pas celle d'une
    # lentille : scope `projecto` et la liste OUVRABLE par la personne (`openable_recordings`, comme `visible_recording!`),
    # sans aucun grant. Un projet qui est une session Academy a son propre écran (404 ici), comme un gabarit, le projet
    # du Builder, un outil éteint ou masqué par le hub (la page v1 reste servie). Une liste simplement lisible sort en
    # `lecture: true`, sans geste. Les gestes passent par les points d'API de la fiche Academy (PATCH /participants/:id,
    # POST /payments, ...), qui ne regardent pas le genre du projet.
    class MyParticipantListsController < TrainingToolController
      def show
        list = outil_list!
        lecture = !list.bucket.writable_by?(Current.user)
        page = ::Academio::PageSession.new(list)
        render json: AcademySessionResource.new(page, params: { lecture: lecture, base_url: request.base_url }).serialize
      end

      def registration
        list = outil_list!
        recording = openable_recordings.where(recordable_type: "Participant", parent_id: list.id).find(params[:registration_id])
        render json: AcademyRegistrationResource.call(recording, writable: list.bucket.writable_by?(Current.user),
                                                                 user: Current.user, base_url: request.base_url)
      end

      private

      def outil_list!
        list = openable_recordings.where(recordable_type: "ParticipantList").find(params[:id])
        projet = list.bucket
        raise ActiveRecord::RecordNotFound unless projet.is_a?(Project) && !projet.academy? && !projet.is_template? && !projet.builder?
        raise ActiveRecord::RecordNotFound unless LienV2.outil_affiche?(list)

        list
      end
    end
  end
end
