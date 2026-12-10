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
      return if redirige_vers_react

      notes = current_hub.idea_notes
      @q = params[:q].to_s.strip
      @categories = notes.categories_employees
      @tags = notes.tags_employes
      @category = @categories.find { |c| c.casecmp?(params[:category].to_s) }
      @tag = @tags.find { |t| t == params[:tag].to_s }
      @filtered = @q.present? || @category || @tag
      @total = notes.count

      scope = notes
      scope = scope.recherche(@q) if @q.present?
      scope = scope.de_categorie(@category) if @category
      scope = scope.taguees(@tag) if @tag
      @ideas = scope.with_rich_text_notes.order(updated_at: :desc)
      @idea = current_hub.idea_notes.new
    end

    def create
      current_hub.idea_notes.create!(idea_params)
      redirect_to academio_ideas_path, notice: t("flash.idea_notes.created")
    rescue ActiveRecord::RecordInvalid => e
      redirect_to academio_ideas_path, alert: e.record.errors.full_messages.to_sentence
    end

    def edit
      @idea = current_hub.idea_notes.find(params[:id])
      return if redirige_vers_react(id: @idea.id) # la modification d'une idée (éditeur riche) est en React
      # Une idée d'avant Lexxy : son texte brut ouvre l'éditeur, pour ne rien perdre.
      @idea.notes = @idea.notes_html if @idea.notes.blank? && @idea.content.present?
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
