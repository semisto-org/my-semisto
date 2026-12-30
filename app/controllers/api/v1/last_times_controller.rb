module Api
  module V1
    # T6 Réunions (ISC-810/817/822) — « La dernière fois » par l'API : le BILAN
    # d'une réunion récurrente, et le geste qui reprend ce qui reste ouvert.
    #
    # Ressource SINGULIÈRE d'un ScheduleEntry (il n'y a qu'une édition
    # précédente), exposée via SON recording — patron AgendaItems/MeetingActions :
    # l'annexe s'expose par son parent, jamais en ressource parallèle.
    #
    # Le calcul est LE MÊME que celui de l'écran (`MeetingRecap`) : deux
    # comptes qui divergeraient vaudraient moins que pas de compte du tout. La
    # borne d'accès aussi — l'édition précédente est celle que le PORTEUR DU
    # JETON peut voir, jamais celle qui existe. Un événement sans « dernière
    # fois » répond 200 avec `last_time: null` : l'absence est une réponse, pas
    # une erreur.
    class LastTimesController < BaseController
      before_action { require_scope!(:projecto) }

      rescue_from MeetingAction::NotPreviousEdition, with: :not_previous_edition
      rescue_from MeetingAction::AlreadySettled, with: :already_settled

      def show
        render json: { last_time: recap && serialize(recap) }
      end

      # ISC-817 — la REPRISE. `meeting_action_id` désigne une action d'une
      # édition ANTÉRIEURE, la dernière ou une plus ancienne (2026-12-24) ; la
      # garde vit au modèle (`carry_forward!`) et ce contrôleur la traduit : 403
      # `not_previous_edition` si l'action ne vient pas d'une édition visible, 409
      # `already_settled` si elle est soldée. Idempotent : reprendre deux fois rend
      # la même ligne. `assignee_id` la confie au passage à quelqu'un d'autre.
      def carry
        head :not_found and return if recap.nil?

        resumption = earlier_action.carry_forward!(to: entry, by: Current.user, assignee_id: params[:assignee_id])
        render json: { meeting_action: serialize_action(resumption, carried: true) }, status: :created
      end

      # « Tout garder » : la reprise de chaque tâche encore ouverte des éditions
      # d'avant et pas encore gardée, en une fois, avec les gardes de `carry`.
      # Idempotent : rejouer ne reprend rien de plus (liste vide).
      def carry_all
        head :not_found and return if recap.nil?

        resumptions = backlog.keep_all!(by: Current.user)
        render json: { meeting_actions: resumptions.map { |a| serialize_action(a, carried: true) } }, status: :created
      end

      # Le tri d'ouverture (2026-12-24) : « Faite » termine la tâche, « Abandonner »
      # la met à la corbeille. Les deux se défont (DELETE).
      def settle    = sorted { |action| action.complete_task!(by: Current.user) }
      def unsettle  = sorted(&:reopen_task!)
      def abandon   = sorted { |action| action.abandon!(by: Current.user) }
      def take_back = sorted(&:take_back!)

      private

      def entry
        @entry ||= visible_recordings.where(recordable_type: "ScheduleEntry")
                                     .find(params[:recording_id]).recordable
      end

      def recap
        return @recap if defined?(@recap)

        @recap = MeetingRecap.for(entry: entry, viewer: Current.user)
      end

      def backlog = @backlog ||= MeetingBacklog.for(entry: entry, viewer: Current.user)

      def earlier_action
        MeetingAction.where(schedule_entry_id: entry.earlier_meetings(Current.user).select(:id))
                     .find_by(id: params[:meeting_action_id]) || raise(MeetingAction::NotPreviousEdition)
      end

      def sorted
        action = earlier_action
        yield action
        render json: { meeting_action: serialize_action(action.reload) }
      end

      def not_previous_edition = render_error("not_previous_edition", :forbidden)
      def already_settled = render_error("already_settled", :conflict)

      def serialize(recap)
        {
          previous_recording_id: recap.previous_recording.id,
          previous_title: recap.previous_recording.title,
          previous_starts_at: recap.previous.starts_at,
          # ISC-1090 (#1173) — un RÉSUMÉ, plus trois puces. `summary` est le texte
          # entier (paragraphes séparés par une ligne vide) ; `summary_paragraphs`
          # évite au client de le redécouper, et `summary_by_nova` dit s'il vient
          # de Nova ou du repli déterministe sur le compte rendu.
          summary: recap.summary,
          summary_paragraphs: recap.summary_paragraphs,
          summary_by_nova: recap.summary_by_nova?,
          total: recap.total,
          settled: recap.settled_count,
          outstanding: recap.outstanding_count,
          # LE bilan par personne — ce que l'écran montre en barres. Jamais la
          # liste brute : celle-ci ne porte que ce qui est resté ouvert.
          tallies: recap.tallies.map { |t|
            { owner_id: t.owner&.id, owner_name: t.owner&.full_name,
              total: t.total, settled: t.settled, outstanding: t.outstanding, percent: t.percent }
          },
          # `carried` dit si CETTE édition l'a déjà reprise — de quoi rendre un
          # client idempotent sans le faire deviner.
          outstanding_actions: recap.outstanding_actions.map { |a| serialize_action(a, carried: recap.carried?(a)) },
          # Toutes les tâches encore ouvertes, de TOUTES les éditions d'avant, avec
          # la réunion où chacune a été notée la première fois.
          open_tasks: backlog.tasks.map { |t|
            serialize_action(t.action, carried: t.kept).merge(
              assignee_ids: t.action.assignee_ids, since_recording_id: t.since.recording.id, since: t.since.starts_at
            )
          }
        }
      end

      def serialize_action(action, carried: nil)
        {
          id: action.id,
          schedule_entry_id: action.schedule_entry_id,
          body: action.body,
          owner_id: action.owner_id,
          state: action.state,
          settled: action.settled?,
          carried_from_id: action.carried_from_id,
          carried: carried,
          todo_recording_id: action.todo_recording_id,
          done_inline_at: action.done_inline_at
        }
      end
    end
  end
end
