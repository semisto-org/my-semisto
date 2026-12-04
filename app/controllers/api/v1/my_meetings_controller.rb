module Api
  module V1
    # v2 : la page d'une réunion en LECTURE (`/app/meetings/:id`), jumelle de
    # l'écran v1 `schedule_entries#show` : l'en-tête, les éditions voisines du
    # même type, qui organise et qui participe, l'ordre du jour avec le descriptif
    # et la note de chaque point, les notes de séance, les tâches relevées et le
    # compte rendu. Les gestes restent sur l'écran v1 (`url_v1`) le temps qu'ils
    # arrivent ici.
    #
    # LA GARDE EST CELLE DE L'ÉCRAN v1 (`visible_recording!`) : scope `projecto`,
    # l'événement OUVRABLE, outil éteint dans le hub = 404. Lecture pure : aucun
    # effet de bord (ni « lu », ni visite), contrairement au `show` v1.
    class MyMeetingsController < BaseController
      before_action -> { require_scope!(:projecto) }

      def show
        render json: { meeting: MeetingPageResource.call(reunion, viewer: Current.user) }
      end

      # « N en ligne » (v1 `meet_presences#count`) : le nombre de personnes dans
      # la visio Google Meet, null hors du créneau, sans Google branché, ou quand
      # Google ne répond pas. Jamais un « 0 » inventé. Même garde que la page.
      def meet_presence
        entry = reunion.recordable
        count = GoogleMeet.presents(entry.meeting_url) if entry.joinable? && entry.meet_presence_window?
        render json: { meet_presence: { count: count } }
      end

      private

      def reunion
        recording = openable_recordings.where(recordable_type: "ScheduleEntry").find(params[:id])
        raise ActiveRecord::RecordNotFound if Tool.disabled_kinds_for(Current.hub).include?(recording.tool_kind)

        recording
      end
    end
  end
end
