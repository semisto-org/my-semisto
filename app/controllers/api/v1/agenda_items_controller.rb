module Api
  module V1
    # ISC-811/822 — l'ordre du jour d'un événement, joignable par l'API : lire,
    # créer, corriger, supprimer, réordonner. L'annexe AgendaItem s'expose via
    # SON recording (le patron CampfireLines), jamais en ressource parallèle.
    #
    # La garde organisateurs (D2) N'EST PAS réécrite ici : elle vit au modèle
    # (`AgendaItem`, before_save/before_destroy) et ce contrôleur ne fait que
    # la TRADUIRE — un porteur de jeton qui n'organise pas l'événement reçoit
    # un 403 `organizers_only`, quelle que soit la porte qu'il emprunte.
    class AgendaItemsController < BaseController
      before_action { require_scope!(:projecto) }
      # ISC-1261 (#1255) — 422 `not_a_meeting` hors mode réunion, en lecture
      # comme en écriture. Inclus APRÈS la garde de scope : on ne renseigne pas
      # la nature d'un événement à un jeton qui n'a pas le droit de le lire.
      include MeetingModeGuarded

      rescue_from AgendaItem::NotOrganizer, with: :organizers_only
      rescue_from AgendaProposal::NoNextMeeting do |e|
        render_error("no_next_meeting", :unprocessable_content, message: e.message)
      end

      def index
        # `rich_text_description` (#1254) au même titre que la note : sans lui,
        # un ordre du jour de quinze points ferait quinze requêtes de plus.
        render json: { agenda_items: entry.agenda_items.includes(:owner, :rich_text_description, note: :rich_text_body).map { |i| serialize(i) } }
      end

      def create
        item = entry.agenda_items.new(item_params)
        item.position ||= (entry.agenda_items.maximum(:position) || -1) + 1
        item.save!
        render json: { agenda_item: serialize(item) }, status: :created
      end

      def update
        item = entry.agenda_items.find(params[:id])
        item.update!(item_params)
        render json: { agenda_item: serialize(item) }
      end

      def destroy
        entry.agenda_items.find(params[:id]).destroy!
        head :no_content
      end

      # L'ordre COMPLET ({ id, position }), même forme que l'écran. Chaque
      # position passe la garde du modèle ; une seule diffusion à la fin.
      def reorder
        AgendaItem.reorder!(entry, reorder_params)
        render json: { agenda_items: entry.agenda_items.reload.includes(:owner, :rich_text_description).map { |i| serialize(i) } }
      end

      # ISC-1063 (#1168) — « traité » / « à traiter » par l'API, même modèle et
      # mêmes refus que l'écran : 403 `organizers_only` (rescue de classe),
      # 422 `pause_not_coverable` (une pause ne se traite pas — au modèle c'est
      # une erreur de programme, ici un refus nommé).
      def cover
        item = entry.agenda_items.find(params[:id])
        item.cover!(Current.user)
        render json: { agenda_item: serialize(item) }
      rescue ArgumentError
        render_error("pause_not_coverable", :unprocessable_content)
      end

      def uncover
        item = entry.agenda_items.find(params[:id])
        item.uncover!(Current.user)
        render json: { agenda_item: serialize(item) }
      end

      # Michael, 2026-12-16 — un point non traité part à la prochaine réunion du
      # même type, comme PROPOSITION (ses organisateurs l'acceptent). Rejouer ne
      # crée pas de doublon. 422 `no_next_meeting` sans édition future,
      # 422 `pause_not_postponable` sur une pause.
      def postpone
        item = entry.agenda_items.find(params[:id])
        proposal = item.postpone!(Current.user)
        target = proposal.schedule_entry
        render json: { agenda_item: serialize(item),
                       postponed_to: { recording_id: target.recording&.id, title: target.recording&.title, starts_at: target.starts_at } }
      rescue ArgumentError
        render_error("pause_not_postponable", :unprocessable_content)
      end

      private

      def entry
        @entry ||= visible_recordings.where(recordable_type: "ScheduleEntry")
                                     .find(params[:recording_id]).recordable
      end

      def item_params
        params.permit(:kind, :title, :owner_id, :duration_minutes, :position, :description)
      end

      def reorder_params
        params.permit(order: [ :id, :position ]).fetch(:order, []).map(&:to_h)
      end

      def organizers_only = render_error("organizers_only", :forbidden)

      def serialize(item)
        {
          id: item.id,
          kind: item.kind,
          title: item.display_title,
          owner_id: item.owner_id,
          duration_minutes: item.duration_minutes,
          position: item.position,
          # ISC-1063 (#1168) — l'état du point voyage avec lui : un client sait
          # ce qui est traité sans second appel, et `state` lui donne les quatre
          # cas du modèle (current / covered / pause / pending) plutôt que de le
          # laisser les recalculer de travers.
          covered: item.covered?,
          covered_at: item.covered_at,
          covered_by: item.covered_by&.then { |u| RecordingResource::PERSONNE.call(u) },
          state: item.state,
          # ISC-1069 (#1169) — la note du point voyage avec lui, comme son état :
          # un client affiche la pastille et l'extrait sans un appel de plus, et
          # ne va chercher le corps complet que s'il ouvre la note.
          has_note: item.note?,
          note_excerpt: item.note_excerpt,
          # #1254 — le DESCRIPTIF du point, écrit à la préparation, voyage de la
          # même façon : un client l'affiche sous le titre sans un appel de plus.
          # Distinct de la note (écrite pendant, par le scribe) — deux surfaces,
          # deux moments. Une pause n'en a jamais (422 à l'écriture).
          has_description: item.description?,
          description_html: item.description_html,
          description_text: item.description_text,
          created_at: item.created_at,
          updated_at: item.updated_at
        }
      end
    end
  end
end
