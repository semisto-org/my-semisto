module HubSettings
  # « To-do List Templates » — le second onglet de leur bibliothèque de modèles,
  # à côté de « Project Templates » que nous avions déjà.
  class TodolistTemplatesController < BaseController
    before_action :set_template, only: %i[show update destroy]

    # La bibliothèque de modèles de liste (liste, ajout, modification, suppression) est en React
    # (`/app/hub/reglages/modeles-listes`) : les deux pages v1 y redirigent, les écritures v1 restent.
    def index
      return if redirige_vers_react

      @templates = current_hub.todolist_templates.ordered.includes(:items, :creator)
    end

    def show
      redirige_vers_react
    end

    def create
      template = current_hub.todolist_templates.create!(
        name: params.require(:todolist_template)[:name],
        description: params.require(:todolist_template)[:description],
        creator: Current.user
      )
      redirect_to hub_settings_todolist_template_path(template)
    end

    def update
      @template.update!(params.require(:todolist_template).permit(:name, :description))
      # Les tâches du modèle arrivent en bloc, une par ligne : c'est la forme
      # sous laquelle on les a en tête (une checklist), et ça évite un écran de
      # gestion ligne à ligne pour un objet qu'on écrit d'une traite.
      if params[:items].is_a?(String)
        # #811 — chaque ligne peut porter son décalage d'échéance (« Planter | J+7 »).
        # L'analyse vit sur `TodolistTemplateItem` : la vue la ré-écrit avec
        # `to_line`, et les deux doivent rester l'inverse l'une de l'autre —
        # sinon rouvrir un modèle pour en corriger le nom perdrait ses décalages.
        @template.replace_items_from_text!(params[:items])
      end
      redirect_to hub_settings_todolist_template_path(@template), notice: t("ui.template_saved")
    end

    def destroy
      @template.destroy!
      redirect_to hub_settings_todolist_templates_path
    end

    private

    def set_template
      @template = current_hub.todolist_templates.find(params[:id])
    end
  end
end
