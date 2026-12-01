module HubSettings
  # #783 — « Projets » : la vue de GOUVERNANCE qui manquait. L'accueil montre
  # bien tous les projets à un admin, mais sous forme de grille orientée
  # « travail du jour » (favoris, récemment visités, activité) : elle ne dit ni
  # le mode d'accès de chaque projet, ni qui en fait partie. Pour répondre à
  # « qui a accès à quoi ? », il fallait ouvrir les projets un par un.
  #
  # Réservée aux admins du hub (décision Michael, 2026-08-20 : pas d'annuaire de
  # projets ouvert à tous les membres). `BaseController` pose déjà
  # `require_hub` + `require_admin` — la règle d'accès n'est pas réécrite ici.
  #
  # 2026-10-07 — la page n'est plus en lecture seule (demande Michael) : quand un
  # nouveau réglage de projet sort, l'activer projet par projet en ouvrant
  # chacun était le même pèlerinage que #783 avait supprimé pour les accès. Les
  # réglages qui tiennent en un geste (accès, suivi du temps, mise en avant,
  # veille de Nova) se basculent ici ; le reste (nom, description, dates) mène à
  # l'écran « Réglages du projet », qu'un admin peut ouvrir sur tout projet.
  class ProjectsController < BaseController
    # Les seuls attributs basculables d'ici. Le statut n'y est PAS : archiver
    # et jeter ont leurs portes à eux (#807), confirmées.
    TOGGLES = %w[access time_tracking_enabled featured nova_watch].freeze

    # 2026-10-28 (Michael) — la liste se range en trois sections : en haut les
    # projets ouverts à tout le hub, puis ceux sur invitation, en bas les
    # archivés (qui gardent ici une porte pour revenir).
    def index
      @projects = current_hub.projects.active.where(is_template: false)
                             .includes(:pole, :members).order(:name).to_a
      @open_projects, @invite_projects = @projects.partition { |p| p.access == "all_access" }
      @archived_projects = current_hub.projects.where(status: "archived", is_template: false)
                                      .includes(:pole).order(:name).to_a
    end

    # Archiver depuis la liste : même transition que le ··· du projet
    # (`Project#archive!`, qui refuse le QG et le Builder), confirmée par la vue.
    def archive
      project = current_hub.projects.active.where(is_template: false).find(params[:id])
      project.archive!
      redirect_to hub_settings_projects_path(anchor: "projets-archives"),
                  notice: t("flash.projects.archived_named", name: project.name)
    rescue Project::HqProtege, Project::BuilderProtege => e
      redirect_to hub_settings_projects_path, alert: e.message
    end

    def unarchive
      project = current_hub.projects.where(status: "archived", is_template: false).find(params[:id])
      project.restore!
      redirect_to hub_settings_projects_path(anchor: "projet-#{project.id}"),
                  notice: t("flash.projects.unarchived", name: project.name)
    end

    def update
      project = current_hub.projects.active.where(is_template: false).find(params[:id])
      attrs = params.require(:project).permit(*TOGGLES)
      # Le QG a déjà son bandeau d'accueil : la mise en avant ne lui sert à rien
      # (même règle que le ··· du projet).
      attrs.delete(:featured) if project.hq?

      if project.update(attrs)
        redirect_to hub_settings_projects_path(anchor: "projet-#{project.id}"),
                    notice: t("flash.projects.updated")
      else
        redirect_to hub_settings_projects_path,
                    alert: t("flash.projects.update_failed", errors: project.errors.full_messages.to_sentence)
      end
    end
  end
end
