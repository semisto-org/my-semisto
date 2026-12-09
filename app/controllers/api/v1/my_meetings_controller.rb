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

      # Les projets où l'événement peut aller (v1 `shared/_recording_management`,
      # « Déplacer vers… ») : ceux où l'on ÉCRIT, du hub courant, actifs, hors
      # gabarit et hors Terranova Builder, Calendrier allumé, jamais le projet
      # actuel ; l'Agenda du hub (le QG) en tête, même sans Calendrier. Réservé à qui écrit dans le projet de départ. La liste est
      # entière, le filtre se fait à l'écran (un hub compte quelques dizaines de projets).
      def move_targets
        recording = reunion
        return render_read_only_project unless recording.bucket.writable_by?(Current.user)
        return render_error("not_movable", :unprocessable_content, type: recording.recordable_type) unless recording.movable?

        render json: { projects: cibles_du_deplacement(recording).map { |p| { id: p.id, name: (p.hq? ? I18n.t("ui.cal_hub_calendar") : p.name) } } }
      end

      # Déplacer l'événement vers un autre projet : le geste de la spine
      # (`Recording#move_to_project!`), la cible lue dans la MÊME liste que
      # `move_targets` : jamais un projet qu'on ne peut pas écrire, ni d'un autre hub.
      def move
        recording = reunion
        return render_read_only_project unless recording.bucket.writable_by?(Current.user)
        return render_error("not_movable", :unprocessable_content, type: recording.recordable_type) unless recording.movable?

        cible = cibles_du_deplacement(recording).find { |p| p.id == params.require(:target_project_id).to_i }
        return render_error("target_project_not_found", :unprocessable_content) unless cible

        recording.move_to_project!(cible, actor: Current.user)
        render json: { meeting: MeetingPageResource.call(recording.reload, viewer: Current.user) }
      end

      # Clore et rouvrir les commentaires (v1 `recordings#close_comments`). La
      # garde d'écriture est celle du modèle (`ProjectWriteGuarded`, 403).
      def close_comments
        recording = reunion
        recording.close_comments!(by: Current.user) unless recording.comments_closed?
        render json: { meeting: MeetingPageResource.call(recording.reload, viewer: Current.user) }
      end

      def reopen_comments
        recording = reunion
        recording.reopen_comments!(by: Current.user) if recording.comments_closed?
        render json: { meeting: MeetingPageResource.call(recording.reload, viewer: Current.user) }
      end

      private

      def cibles_du_deplacement(recording)
        Project.event_move_targets_for(Current.user, Current.hub, excluding: recording.bucket_id)
      end

      def reunion
        recording = openable_recordings.where(recordable_type: "ScheduleEntry").find(params[:id])
        raise ActiveRecord::RecordNotFound if Tool.disabled_kinds_for(Current.hub).include?(recording.tool_kind)

        recording
      end
    end
  end
end
