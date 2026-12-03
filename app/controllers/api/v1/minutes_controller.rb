module Api
  module V1
    # T8 Réunions (ISC-815/832/822) — le COMPTE RENDU d'un événement, par la
    # spine : demander sa rédaction à Nova, et re-prévenir les participants.
    # L'annexe s'expose via SON recording (patron AgendaItems), jamais en
    # ressource parallèle.
    #
    # Les trois gardes (organisateur, réunion terminée, compte rendu humain
    # protégé) N'ONT PAS de double ici : elles vivent au modèle
    # (`ScheduleEntry#request_minutes!`) et ce contrôleur les TRADUIT. Un
    # porteur de jeton qui n'organise pas reçoit un 403 quelle que soit la
    # porte qu'il emprunte ; `force=true` acquitte l'écrasement, il ne le force
    # pas contre la règle.
    #
    # La lecture du compte rendu, elle, existe déjà : `RecordingResource` le
    # sert avec l'événement (`minutes`, `minutes_written`, `minutes_by_nova`).
    class MinutesController < BaseController
      before_action { require_scope!(:projecto) }
      # ISC-1261 (#1255) — 422 `not_a_meeting` hors mode réunion, en lecture
      # comme en écriture. Inclus APRÈS la garde de scope : on ne renseigne pas
      # la nature d'un événement à un jeton qui n'a pas le droit de le lire.
      include MeetingModeGuarded

      # Chaque demande met Nova au travail : au-delà de 5 en 10 minutes par
      # personne, c'est une boucle, pas un geste.
      rate_limit to: 5, within: 10.minutes, only: :create, store: MeetingMinutesJob::Cadence, name: "minutes",
                 by: -> { Current.user&.id || request.remote_ip },
                 with: -> { render_error("rate_limited", :too_many_requests) }

      rescue_from ScheduleEntry::NotOrganizerError, with: :organizers_only
      rescue_from ScheduleEntry::MeetingStateError, with: :wrong_state
      rescue_from ScheduleEntry::MinutesOverwriteError, with: :minutes_by_hand

      def create
        entry.request_minutes!(Current.user, force: ActiveModel::Type::Boolean.new.cast(params[:force]))
        render json: { status: "queued" }, status: :accepted
      end

      def share
        raise ScheduleEntry::NotOrganizerError unless entry.actionable_by?(Current.user) # ISC-1041 (#1161)
        raise ScheduleEntry::MeetingStateError, "no minutes" unless entry.minutes?

        entry.notify_minutes!(actor: Current.user)
        head :no_content
      end

      # Parité interface ↔ API — ÉCRIRE le compte rendu à la main (ISC-1034).
      # Ouvert à quiconque VOIT l'événement, comme à l'écran ; même porte de
      # modèle (`write_minutes_by_hand!`, qui oublie le résumé de Nova devenu
      # faux) et même trace d'activité. `minutes` est du HTML ; la chaîne vide
      # est légitime (vider le compte rendu), c'est l'ABSENCE de la clé qui est
      # une erreur de client.
      def update
        raise ActionController::ParameterMissing, :minutes unless params.key?(:minutes)

        entry.write_minutes_by_hand!(Current.user, params[:minutes].to_s)
        entry.recording.record_event!(actor: Current.user, action: "updated")
        render json: RecordingResource.new(entry.recording.reload).serialize
      end

      private

      def entry
        @entry ||= visible_recordings.where(recordable_type: "ScheduleEntry")
                                     .find(params[:recording_id]).recordable
      end

      def organizers_only = render_error("organizers_only", :forbidden)
      def wrong_state = render_error("meeting_wrong_state", :conflict)
      def minutes_by_hand = render_error("minutes_by_hand", :conflict)
    end
  end
end
