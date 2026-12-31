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
class DossiersDesProjets
  ACTIVITE_MAX = 12

  attr_reader :user, :hub

  def initialize(user, hub)
    @user = user
    @hub = hub
  end

  # La rangée : `[{ id, hub_id, name, icon, color, projets_total }]`, dans l'ordre posé à la main.
  def rangee
    accounts = visibles.where.not(folder_id: nil).group(:folder_id).count
    populated = hub.projects.active.where(is_template: false).where.not(folder_id: nil).distinct.pluck(:folder_id).to_set
    hub.folders.ordered.reject { |f| populated.include?(f.id) && !accounts.key?(f.id) }
       .map { |f| entete(f).merge(projets_total: accounts[f.id].to_i) }
  end

  # La page d'un dossier du hub : son en-tête, ses projets (la ligne de la liste
  # des projets), l'activité du dossier seul, la porte de ses archivés.
  def page(folder)
    projects = visibles.where(folder_id: folder.id)
    rows = ProjetsPersonnels.new(user, vue: "all").lignes_du_hub(hub, projects).sort_by { |l| l[:name].downcase }
    {
      dossier: entete(folder).merge(projets_total: rows.size),
      hub: { id: hub.id, name: hub.name },
      projets: rows,
      activite: activite(rows.map { |l| l[:id] }),
      archives_total: Project.accessible_to(user, hub).where(folder_id: folder.id, status: "archived", is_template: false).count
    }
  end

  private

  def visibles = Project.accessible_to(user, hub).active.where(is_template: false)

  def entete(folder)
    { id: folder.id, hub_id: hub.id, name: folder.name, icon: folder.icon.presence,
      color: ApplicationController.helpers.folder_color(folder) }
  end

  # La spine Event, bornée aux projets du dossier VISIBLES par la personne.
  def activite(ids)
    helps = ApplicationController.helpers
    Event.where(bucket_id: ids).recent.includes(:actor, :bucket, :target).limit(ACTIVITE_MAX).map do |e|
      {
        id: e.id,
        acteur: e.actor&.display_name,
        texte: ActiviteDuProjet.texte(helps.activity_summary(e)),
        contexte: helps.activity_context_label(e),
        le: e.created_at.iso8601,
        lien: lien(e)
      }
    end
  end

  # L'élément touché s'ouvre dans l'écran qui le lit ; à défaut, le projet.
  def lien(event)
    target = event.target
    return ActiviteDuProjet.lien(target) if target.is_a?(Recording) && target.bucket.is_a?(Project)

    event.bucket ? { app: "/projects/#{event.bucket_id}" } : nil
  end
end
