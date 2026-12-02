module Api
  module V1
    # v2 : la page d'une session Academy, onglets « Inscrit·es » et « Aperçu »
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
        list = session_list!
        lecture = !list.bucket.writable_by?(Current.user)
        page = ::Academio::PageSession.new(list)
        render json: AcademySessionResource.new(page, params: { lecture: lecture, base_url: request.base_url }).serialize
      end

      # L'onglet « Aperçu » (v1 `ParticipantLists::OverviewsController#show`) :
      # même garde que l'onglet « Inscrit·es ». Les séances sont celles que la
      # personne VOIT (`visible_recordings`), annulées comprises, comme en v1.
      def apercu
        list = session_list!
        activity = list.bucket
        seances = visible_recordings.active
                                    .where(recordable_type: "ScheduleEntry", bucket_id: activity.id)
                                    .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
                                    .where("se.starts_at IS NOT NULL")
                                    .order(Arel.sql("se.starts_at ASC"))
                                    .preload(:recordable)
                                    .to_a
        page = Apercu.new(list, activity, ::Academio::SessionHeader.new(list), seances,
                          activity.tools.find_by(kind: "schedule")&.root_recording,
                          !activity.writable_by?(Current.user))
        render json: AcademySessionApercuResource.new(page).serialize
      end

      private

      Apercu = Data.define(:list, :activity, :header, :seances, :calendrier, :lecture)

      def session_list!
        list = openable_recordings.where(recordable_type: "ParticipantList").find(params[:id])
        raise ActiveRecord::RecordNotFound unless list.bucket&.academy?
        raise ActiveRecord::RecordNotFound if Tool.disabled_kinds_for(Current.hub).include?(list.tool_kind)

        list
      end
    end
  end
end
