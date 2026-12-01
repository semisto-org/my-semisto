module Api
  module V1
    # ISC-1069 (#1169) — la note PARTAGÉE d'un point d'ordre du jour, par l'API.
    # Ressource singulière sous le point, elle-même exposée via SON recording
    # (patron `AgendaItemsController` / `CampfireLines`) : jamais une ressource
    # parallèle.
    #
    # Écriture ouverte à quiconque VOIT l'événement — pas de garde organisateur
    # ici, contrairement à l'ordre du jour lui-même : c'est la note DE LA
    # RÉUNION. Les seuls refus sont ceux du modèle, traduits : 422
    # `pause_has_no_note` (une pause ne se documente pas), 404 hors du hub,
    # 401 sans jeton, 403 sans scope `projecto`.
    class AgendaNotesController < BaseController
      before_action { require_scope!(:projecto) }
      # ISC-1261 (#1255) — 422 `not_a_meeting` hors mode réunion, en lecture
      # comme en écriture. Inclus APRÈS la garde de scope : on ne renseigne pas
      # la nature d'un événement à un jeton qui n'a pas le droit de le lire.
      include MeetingModeGuarded

      rescue_from AgendaNote::PauseHasNoNote, with: :pause_has_no_note

      def show
        render json: { agenda_note: serialize(item, item.note) }
      end

      # PUT — l'écriture. Idempotente : la note naît à la première et se réécrit
      # ensuite. `background` existe aussi ici, et pour la même raison qu'à
      # l'écran : un client qui sauvegarde en partant ne doit pas pouvoir vider
      # une note (la garde vit au modèle, l'API ne la contourne pas).
      def update
        # `params.require` refuserait `body_html: ""` — or la chaîne vide est
        # une valeur LÉGITIME ici (vider une note est un geste), et c'est
        # l'ABSENCE du paramètre qui est une erreur de client. On distingue les
        # deux, sinon on renverrait 400 à qui efface volontairement.
        raise ActionController::ParameterMissing, :body_html unless params.key?(:body_html)

        note = AgendaNote.write!(agenda_item: item, user: Current.user,
                                 html: params[:body_html].to_s,
                                 background: ActiveModel::Type::Boolean.new.cast(params[:background]).present?)
        render json: { agenda_note: serialize(item, note) }
      end

      private

      def entry
        @entry ||= visible_recordings.where(recordable_type: "ScheduleEntry")
                                     .find(params[:recording_id]).recordable
      end

      def item = @item ||= entry.agenda_items.find(params[:agenda_item_id])

      def pause_has_no_note = render_error("pause_has_no_note", :unprocessable_content)

      # Une note qui n'existe pas encore se sérialise en note VIDE plutôt qu'en
      # 404 : côté client, « ce point n'a pas de notes » et « ce point a une
      # note vide » sont le même fait, et un 404 obligerait chaque client à
      # traiter un cas de plus pour rien.
      def serialize(agenda_item, note)
        {
          agenda_item_id: agenda_item.id,
          body_html: note&.body&.body&.to_html.to_s,
          body_text: note&.plain_text.to_s,
          has_note: note&.content? || false,
          excerpt: note&.content? ? note.excerpt : nil,
          last_author: note&.last_author&.then { |u| RecordingResource::PERSONNE.call(u) },
          updated_at: note&.updated_at
        }
      end
    end
  end
end
