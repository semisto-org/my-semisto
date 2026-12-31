# v2 : les dossiers de projets d'un hub, pour l'app React (`folders#show` et la
# rangée « Dossiers » de l'accueil v1).
#
# Aucune règle d'accès n'est réécrite : on reprend celles de la v1.
#   · ce qu'on VOIT d'un dossier, ce sont ses projets actifs que `user` peut
#     ouvrir (`Project.accessible_to`, hors modèles) : un projet sur invitation
#     dont on n'est pas membre n'y figure ni dans la liste, ni dans le compte,
#     ni dans le fil d'activité ;
#   · la rangée cache un dossier dont on ne voit AUCUN projet alors qu'il en a
#     (ISC-909) ; un dossier réellement vide reste visible, c'est une cible de
#     rangement.
# Créer, renommer et supprimer un dossier passent par `POST|PATCH|DELETE
# /api/v1/folders` (les mêmes portes que l'écran v1 : tout membre du hub).
class ProjectFolders
  MAX_ACTIVITY = 12

  attr_reader :user, :hub

  def initialize(user, hub)
    @user = user
    @hub = hub
  end

  # La rangée : `[{ id, hub_id, name, icon, color, projects_total }]`, dans l'ordre posé à la main.
  def rangee
    accounts = visible.where.not(folder_id: nil).group(:folder_id).count
    populated = hub.projects.active.where(is_template: false).where.not(folder_id: nil).distinct.pluck(:folder_id).to_set
    hub.folders.ordered.reject { |f| populated.include?(f.id) && !accounts.key?(f.id) }
       .map { |f| entete(f).merge(projects_total: accounts[f.id].to_i) }
  end

  # La page d'un dossier du hub : son en-tête, ses projets (la ligne de la liste
  # des projets), l'activité du dossier seul, la porte de ses archivés.
  def page(folder)
    projects = visible.where(folder_id: folder.id)
    rows = PersonalProjects.new(user, vue: "all").hub_rows(hub, projects).sort_by { |l| l[:name].downcase }
    {
      dossier: entete(folder).merge(projects_total: rows.size),
      hub: { id: hub.id, name: hub.name },
      projets: rows,
      activite: activite(rows.map { |l| l[:id] }),
      archives_total: Project.accessible_to(user, hub).where(folder_id: folder.id, status: "archived", is_template: false).count
    }
  end

  private

  def visible = Project.accessible_to(user, hub).active.where(is_template: false)

  def entete(folder)
    { id: folder.id, hub_id: hub.id, name: folder.name, icon: folder.icon.presence,
      color: ApplicationController.helpers.folder_color(folder) }
  end

  # La spine Event, bornée aux projets du dossier VISIBLES par la personne.
  def activite(ids)
    helps = ApplicationController.helpers
    Event.where(bucket_id: ids).recent.includes(:actor, :bucket, :target).limit(MAX_ACTIVITY).map do |e|
      {
        id: e.id,
        actor: e.actor&.display_name,
        texte: ProjectActivity.texte(helps.activity_summary(e)),
        contexte: helps.activity_context_label(e),
        le: e.created_at.iso8601,
        lien: lien(e)
      }
    end
  end

  # L'élément touché s'ouvre dans l'écran qui le lit ; à défaut, le projet.
  def lien(event)
    target = event.target
    return ProjectActivity.lien(target) if target.is_a?(Recording) && target.bucket.is_a?(Project)

    event.bucket ? { app: "/projects/#{event.bucket_id}" } : nil
  end
end
