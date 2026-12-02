module Api
  module V1
    # v2 : la page d'une session Academy, onglet « Inscrit·es »
    # (`GET /api/v1/my/academy/sessions/:id`, `:id` = recording de la
    # ParticipantList), pour l'écran React `/app/academy/sessions/:id`.
    #
    # LA GARDE EST CELLE DE L'ÉCRAN v1 (`ParticipantListsController#show`), pas
    # celle de la lentille : scope `projecto` (membre du hub) et la liste
    # OUVRABLE par la personne (`openable_recordings`, comme `visible_recording!`),
    # outil éteint dans le hub = 404 (ISC-838 : un coordinateur n'a pas à porter
    # `academio` pour gérer SA formation). Une session simplement lisible sort en
    # `lecture: true`, sans geste, comme l'écran v1 (ISC-1072).
    class MyAcademySessionsController < TrainingToolController
      def show
        list = openable_recordings.where(recordable_type: "ParticipantList").find(params[:id])
        raise ActiveRecord::RecordNotFound unless list.bucket&.academy?
        raise ActiveRecord::RecordNotFound if Tool.disabled_kinds_for(Current.hub).include?(list.tool_kind)

        lecture = !list.bucket.writable_by?(Current.user)
        page = ::Academio::PageSession.new(list)
        render json: AcademySessionResource.new(page, params: { lecture: lecture, base_url: request.base_url }).serialize
      end
    end
  end
end
