module Api
  module V1
    # T3 Réunions (ISC-828/822) — le point courant par la spine, en ressource
    # SINGULIÈRE du recording (même patron que les transitions de statut) :
    # PATCH { agenda_item_id } le pose, DELETE le libère. La garde —
    # organisateurs seulement, réunion en cours — vit au MODÈLE et l'API la
    # TRADUIT, jamais ne la réécrit : un jeton de non-organisateur reçoit le
    # même 403 `organizers_only` que l'écran, quelle que soit la porte.
    class CurrentAgendaItemsController < BaseController
      before_action { require_scope!(:projecto) }
      # ISC-1261 (#1255) — 422 `not_a_meeting` hors mode réunion, en lecture
      # comme en écriture. Inclus APRÈS la garde de scope : on ne renseigne pas
      # la nature d'un événement à un jeton qui n'a pas le droit de le lire.
      include MeetingModeGuarded

      rescue_from ScheduleEntry::NotOrganizerError, with: :organizers_only
      rescue_from ScheduleEntry::MeetingStateError, with: :meeting_wrong_state

      def update
        item = entry.agenda_items.find(params.require(:agenda_item_id))
        entry.move_to_agenda_item!(item, Current.user)
        render json: serialize(entry)
      end

      def destroy
        entry.move_to_agenda_item!(nil, Current.user)
        render json: serialize(entry)
      end

      # Parité interface ↔ API — « Terminer ce point » : le point courant est
      # marqué traité et le curseur avance au suivant NON traité de l'ODJ (il se
      # libère au bout). Même méthode que l'écran
      # (`ScheduleEntry#finish_current_agenda_item!`) ; 409 `meeting_wrong_state`
      # quand aucun point n'est en cours.
      def finish
        entry.finish_current_agenda_item!(Current.user)
        render json: serialize(entry.reload)
      end

      private

      def entry
        @entry ||= visible_recordings.where(recordable_type: "ScheduleEntry")
                                     .find(params[:recording_id]).recordable
      end

      def serialize(entry)
        {
          current_agenda_item: {
            current_agenda_item_id: entry.current_agenda_item_id,
            current_agenda_item_since: entry.current_agenda_item_since
          }
        }
      end

      def organizers_only = render_error("organizers_only", :forbidden)
      def meeting_wrong_state(e) = render_error("meeting_wrong_state", :conflict, message: e.message)
    end
  end
end
