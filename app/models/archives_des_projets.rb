# v2 : « Projets archivés » du hub (`projects#archives` en v1), pour l'app React.
#
# Mêmes règles que la v1 : les projets archivés que `user` peut ouvrir
# (`Project.accessible_to`, hors modèles), filtrés sur un dossier du hub
# (un dossier d'un autre hub est un 404), et, pour les ADMINS du hub seuls, les
# projets à la corbeille (restaurés depuis la corbeille du hub). Désarchiver est
# `PATCH /projects/:id` (`status: active`), réservé à qui gère le projet : le
# bouton n'est offert qu'à eux.
class ArchivesDesProjets
  attr_reader :user, :hub, :dossier

  def initialize(user, hub, dossier_id: nil)
    @user = user
    @hub = hub
    @dossier = dossier_id.present? ? hub.folders.find(dossier_id) : nil
    @admin = Membership.exists?(user_id: user.id, hub_id: hub.id, role: "admin")
  end

  def as_json(*)
    {
      hub: { id: hub.id, name: hub.name },
      dossier: dossier && { id: dossier.id, name: dossier.name },
      admin_du_hub: @admin,
      corbeille_jours: TrashPurgeJob::RETENTION.in_days.to_i,
      archives: archives.map { |p| ligne(p) },
      corbeille: corbeille.map { |p| ligne(p).merge(trashed_at: p.trashed_at&.iso8601) }
    }
  end

  private

  def archives
    portee = Project.accessible_to(user, hub).where(status: "archived", is_template: false)
    portee = portee.where(folder_id: dossier.id) if dossier
    liste = portee.includes(:pole, :folder).order(:name).to_a
    # Une seule lecture : les projets dont je suis admin (pas deux requêtes par projet).
    @geres = @admin ? Set.new : ProjectMembership.where(user_id: user.id, project_id: liste.map(&:id), role: "admin").pluck(:project_id).to_set
    liste
  end

  def corbeille
    return [] unless @admin

    base = hub.projects.trashed.where(is_template: false)
    base = base.where(folder_id: dossier.id) if dossier
    base.includes(:pole, :folder).order(trashed_at: :desc, name: :asc).to_a
  end

  def ligne(projet)
    {
      id: projet.id,
      name: projet.name,
      dossier: projet.folder&.name,
      pole_color: ApplicationController.helpers.pole_color_of(projet.pole),
      peut_desarchiver: @admin || @geres.include?(projet.id)
    }
  end
end
