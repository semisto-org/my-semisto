module HubSettings
  # #111 / #133 (Basecamp art. 1094) — écran de gestion des templates de projet.
  # Les templates sont des projets ordinaires marqués is_template ; ce contrôleur
  # les liste, en crée, et pilote leur cycle de vie (renommer, dupliquer, archiver,
  # corbeille, restaurer). Instancier un projet depuis un template réutilise le
  # chemin POST /projects/from_template existant.
  class TemplatesController < BaseController
    before_action :set_template, only: %i[update destroy duplicate archive restore]

    # La bibliothèque des modèles est en React (`/app/hub/reglages/modeles`, actifs et archivés sur la même page) :
    # les deux pages v1 y redirigent après la garde admin. Les gestes (POST, PATCH, DELETE) restent servis.
    def index
      return if redirige_vers_react

      @query = params[:q].to_s.strip
      @templates = hub_templates.active.order(:name)
      @templates = @templates.where("name ILIKE ?", "%#{Project.sanitize_sql_like(@query)}%") if @query.present?
    end

    def archived
      return if redirige_vers_react

      @templates = hub_templates.where(status: "archived").order(:name)
    end

    def create
      Project.create_template!(hub: current_hub, name: params[:name], creator: Current.user)
      redirect_to hub_settings_templates_path, notice: t("flash.templates.created")
    end

    def update
      @template.update!(name: template_params[:name].to_s.strip.presence || @template.name)
      redirect_to hub_settings_templates_path, notice: t("flash.templates.renamed")
    end

    # Dupliquer = re-cloner le template (outils + contenu des to-dos) ; le résultat
    # reste un template (et non un projet instancié).
    def duplicate
      @template.duplicate_template!(creator: Current.user)
      redirect_to hub_settings_templates_path, notice: t("flash.templates.duplicated")
    end

    def archive
      @template.archive!
      redirect_to hub_settings_templates_path, notice: t("flash.templates.archived")
    end

    def restore
      @template.restore!
      redirect_to archived_hub_settings_templates_path, notice: t("flash.templates.restored")
    end

    def destroy
      @template.trash!
      redirect_to hub_settings_templates_path, notice: t("flash.templates.trashed")
    end

    private

    def hub_templates = current_hub.projects.where(is_template: true)

    # Scopé au hub courant : impossible de piloter le template d'un autre hub.
    def set_template
      @template = hub_templates.find(params[:id])
    end

    def template_params
      params.require(:template).permit(:name)
    end
  end
end
