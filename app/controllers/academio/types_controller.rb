module Academio
  # Phase 6b.2a — surface de gestion du référentiel « types d'activité » du hub.
  # Grant-gated (hérite d'InterfaceController, interface_key academio) et hub-scopé
  # via `current_hub.training_types` (ISC-204). CRUD simple : liste + création +
  # édition + suppression. La couleur est choisie dans la palette figée du modèle.
  class TypesController < InterfaceController
    self.interface_key = "academio"

    def index
      return redirige_vers_react # le catalogue est en React (`/app/academy/types`)

      @types = current_hub.training_types.order(:name)
    end

    # 2026-10-28 (Michael) — « Ajouter un type d'activité » ouvre le formulaire
    # COMPLET (couleur, notes, page web, gabarit…), plus une ligne nom + phrase.
    def new
      return redirige_vers_react # « Ajouter un type d'activité » est en React (`/app/academy/types/new`)

      prises = current_hub.training_types.pluck(:color)
      @type = current_hub.training_types.new(color: (TrainingType::COLORS - prises).first || TrainingType::COLORS.last)
      @trainer_candidates = Contact.animateurs_proposables(current_hub, [])
    end

    def create
      attrs = type_params
      # Créée depuis le catalogue, sans nuancier : la première couleur libre de la
      # palette, pour que deux activités ne se confondent pas dans le planning.
      if attrs[:color].blank?
        prises = current_hub.training_types.pluck(:color)
        attrs = attrs.merge(color: (TrainingType::COLORS - prises).first || TrainingType::COLORS.last)
      end
      type = current_hub.training_types.create!(attrs)
      # La page du type créé, d'où l'on organise sa première session.
      redirect_to academio_activity_path(type), notice: t("flash.training_types.created")
    rescue ActiveRecord::RecordInvalid => e
      @type = e.record
      @trainer_candidates = Contact.animateurs_proposables(current_hub, @type.trainer_ids)
      flash.now[:alert] = e.record.errors.full_messages.to_sentence
      render :new, status: :unprocessable_entity
    end

    # Édition du GABARIT complet (checklist, tâches, catégories/packs par défaut,
    # formateurs, galerie) — écran dédié, trop riche pour la ligne inline.
    def edit
      @type = current_hub.training_types.find(params[:id])
      # Le gabarit est la fiche React (`/app/academy/types/:id`) ; le type est celui du hub courant (404 sinon).
      # Des notes que l'éditeur ne sait pas garder (une vidéo, un cadre intégré) restent à la page v1 : la
      # fiche React les montre en lecture seule et ne les réécrit pas, la v1 est alors la seule à les éditer.
      return if EditeurRiche.relisible_avec_pieces?(@type.notes) && redirige_vers_react(id: @type.id)

      @trainer_candidates = Contact.animateurs_proposables(current_hub, @type.trainer_ids)
      # Le COÛT de la suppression : supprimer un type DÉTACHE les activités qui le portent
      # (`dependent: :nullify`) — elles perdent leur type et leur couleur de repérage dans
      # le planning. La confirmation annonce ce prix, elle ne pose pas une question vide.
      @attached_activities = current_hub.projects.active
                                        .where(kind: "academy", is_template: false, training_type_id: @type.id)
                                        .count
    end

    def update
      type = current_hub.training_types.find(params[:id])
      type.update!(type_params)
      # « Modifier la fiche » depuis la page de l'activité y ramène.
      destination = params[:retour] == "activite" ? academio_activity_path(type) : academio_types_path
      redirect_to destination, notice: t("flash.training_types.updated")
    rescue ActiveRecord::RecordInvalid => e
      redirect_to academio_types_path, alert: e.record.errors.full_messages.to_sentence
    end

    def destroy
      type = current_hub.training_types.find(params[:id])
      if type.destroy
        redirect_to academio_types_path, notice: t("flash.training_types.deleted")
      else
        redirect_to edit_academio_type_path(type), alert: t("academio.types.has_experience_slots")
      end
    end

    private

    # La ligne inline (index) ne pose que nom/desc/couleur ; l'écran d'édition pose
    # tout le gabarit. Les writers du modèle parsent les blocs texte (catégories/packs)
    # et les listes multi-lignes (checklist/tâches/galerie).
    def type_params
      params.require(:training_type).permit(*TrainingType::EDITABLE_ATTRIBUTES)
    end
  end
end
