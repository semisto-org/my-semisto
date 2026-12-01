module ScheduleEntries
  # ISC-1065→1067 (#1169) puis ISC-1437→1441 (2026-09-21) — LA NOTE PARTAGÉE
  # D'UN POINT D'ORDRE DU JOUR, par l'écran. Ressource SINGULIÈRE du point : il
  # n'y a pas d'id à connaître, il y en a exactement une, créée implicitement à
  # la première écriture (patron `MeetingNotesController`).
  #
  # Deux gestes, et un seul écrit :
  #   • `show`    — la MODALE (défaut) ou le PANNEAU de la colonne de notes
  #                 (`?panel=1`), chargés dans une frame par utilisateur : les
  #                 seules surfaces qui ont le droit de dépendre du lecteur
  #                 (jeton CSRF, son id et son prénom pour le curseur) ;
  #   • `update`  — la persistance de l'HTML. Le texte VIT dans le document Yjs
  #                 (`CollabDocChannel`) ; ce que ce PATCH écrit, c'est la copie
  #                 lisible d'`AgendaNote#body` — extrait, pastille, mur, API,
  #                 lecture après coup. Répond 204 : l'éditeur est déjà à l'écran
  #                 chez l'acteur, et les autres tiennent le même document.
  #
  # Il n'y a PLUS de plume (`claim`/`release`, 2026-09-09 → 2026-09-21) : le
  # verrou souple laissait qui la reprenait écrire sur une copie périmée et
  # écraser l'autre — vécu au premier CA. Le CRDT fusionne ; personne ne prend
  # rien à personne.
  #
  # AUCUNE garde de rôle : ni organisateur, ni auteur. La note est celle de la
  # réunion, pas de quelqu'un (ISC-1064). La frontière est celle de la page —
  # `visible_recording!` — et le modèle tient le reste (pause, sauvegarde de
  # fond qui ne vide jamais rien).
  class AgendaNotesController < ApplicationController
    before_action :require_hub
    before_action :set_item

    rescue_from AgendaNote::PauseHasNoNote, with: -> { head :unprocessable_content }

    def show
      # Une pause n'a pas de note : l'écran ne rend même pas l'affordance, donc
      # arriver ici est une URL forgée. On refuse par le MÊME refus nommé que
      # l'écriture plutôt que d'ouvrir une surface qui ne mène nulle part.
      raise AgendaNote::PauseHasNoNote if @item.pause?

      @note = @item.note
      return unless panel?

      @points = @entry.agenda_items.ordered.where(kind: "point").includes(:owner).to_a
      render :panel
    end

    def update
      AgendaNote.write!(agenda_item: @item, user: Current.user,
                        html: params.require(:agenda_note)[:body],
                        background: background?)
      head :no_content
    end

    private

    # Le drapeau que pose le contrôleur Stimulus quand la sauvegarde part de
    # `disconnect()` (navigation, clone de cache Turbo, fermeture d'onglet).
    # Il ne change RIEN à ce qui est écrit — il change ce qu'on refuse d'écrire.
    def background? = ActiveModel::Type::Boolean.new.cast(params[:background]).present?

    def panel? = ActiveModel::Type::Boolean.new.cast(params[:panel]).present?

    def set_item
      @recording = visible_recording!("ScheduleEntry", params[:schedule_entry_id])
      @entry = @recording.recordable
      @item = @entry.agenda_items.find(params[:agenda_item_id])
    end
  end
end
