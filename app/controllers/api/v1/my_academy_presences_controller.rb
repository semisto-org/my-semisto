module Api
  module V1
    # v2 : les présences d'une session Academy (`:id` = recording de la
    # ParticipantList), pour les écrans React `/app/academy/sessions/:id/attendance`
    # (la matrice, v1 `participant_lists/attendances#show`) et
    # `/app/academy/sessions/:id/day-of` (l'accueil du jour, v1
    # `participant_lists/day_of#show`).
    #
    # LA GARDE EST CELLE DE L'ÉCRAN v1 (`visible_recording!`) : scope `projecto`
    # (membre du hub), la liste OUVRABLE par la personne, une activité `kind:
    # academy`, outil éteint dans le hub = 404. Aucun grant `academio` (ISC-838).
    # Les lignes et les colonnes se lisent dans `visible_recordings`, comme
    # l'écran. Une session simplement lisible sort en `lecture: true` : l'écran
    # n'offre pas la bascule, et `POST /participant_lists/:id/attendance/toggle`
    # la refuse de toute façon (403 `read_only_project`).
    class MyAcademyPresencesController < TrainingToolController
      def show
        page = ::Academio::PagePresences.new(liste!, scope: visible_recordings)
        render json: AcademyPresencesResource.new(page, params: { lecture: lecture? }).serialize
      end

      def jour_j
        page = ::Academio::PagePresences.new(liste!, scope: visible_recordings, seance: params[:seance])
        render json: AcademyJourJResource.new(page, params: { lecture: lecture? }).serialize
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
