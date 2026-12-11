module Academio
  # Phase 6b (parité Academy, inc. 6) — le backlog d'IDÉES d'activités du hub.
  # Grant-gated (InterfaceController, academio) et hub-scopé : toute lecture/écriture
  # passe par `current_hub.idea_notes`, aucune fuite inter-hubs (ISC-204). CRUD :
  # liste + création + édition (titre/contenu/catégorie/tags) + suppression.
  class IdeasController < InterfaceController
    self.interface_key = "academio"

    # 2026-10-07 (Michael) — RETROUVER une note : recherche plein texte (titre,
    # notes, catégorie, tags) et deux filtres, catégorie et tag. Même barre que
    # l'annuaire (formulaire GET hors de la Turbo Frame des résultats).
    def index
      # Le carnet et « Noter une idée » (`?nouveau=1`) sont en React (`/app/academy/idees`).
      redirige_vers_react
    end

    def create
      current_hub.idea_notes.create!(idea_params)
      redirect_to academio_ideas_path, notice: t("flash.idea_notes.created")
    rescue ActiveRecord::RecordInvalid => e
      redirect_to academio_ideas_path, alert: e.record.errors.full_messages.to_sentence
    end

    def edit
      @idea = current_hub.idea_notes.find(params[:id])
      redirige_vers_react(id: @idea.id) # la modification d'une idée (éditeur riche) est en React
    end

    def update
      # Les notes riches remplacent le texte brut : on le vide pour qu'il ne
      # réapparaisse pas si l'on efface les notes.
      attrs = idea_params
      attrs = attrs.merge(content: "") if attrs.key?(:notes)
      current_hub.idea_notes.find(params[:id]).update!(attrs)
      redirect_to academio_ideas_path, notice: t("flash.idea_notes.updated")
    rescue ActiveRecord::RecordInvalid => e
      redirect_to academio_ideas_path, alert: e.record.errors.full_messages.to_sentence
    end

    def destroy
      current_hub.idea_notes.find(params[:id]).destroy
      redirect_to academio_ideas_path, notice: t("flash.idea_notes.deleted")
    end

    # PROMOUVOIR — l'idée devient une activité. C'est le geste qui remplace l'ancien statut
    # « Idée » d'une activité : on ne crée plus une activité fantôme qu'on étiquette « idée »,
    # on note l'idée dans le carnet, puis on la promeut quand elle prend corps.
    # L'idée disparaît du carnet : elle n'est pas dupliquée, elle est DEVENUE l'activité.
    #
    # Retour terrain du 2026-10-05 (Michael) : le geste passe par une MODALE qui
    # confirme et laisse corriger le nom (par défaut, le titre de l'idée). Un clic
    # isolé créait l'activité tout de suite, et on en créait sans le vouloir.
    def promote
      # Refonte, étape 6 — elle devient une entrée du catalogue, et l'on atterrit
      # sur sa page, d'où l'on organise la première session.
      activity = current_hub.idea_notes.find(params[:id]).promote!(name: params[:name])
      redirect_to academio_activity_path(activity), notice: t("flash.idea_notes.promoted", name: activity.name)
    rescue ActiveRecord::RecordInvalid => e
      redirect_to academio_ideas_path, alert: e.record.errors.full_messages.to_sentence
    end

    private

    def idea_params
      params.require(:idea_note).permit(*IdeaNote::EDITABLE_ATTRIBUTES)
    end
  end
end
