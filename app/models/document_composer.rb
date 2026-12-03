# v2 : ce que l'écran « Nouveau document » demande (`DocumentsController#new`
# en v1), pour l'app React : le dossier où il naîtra, qui « abonnés »
# préviendra et qui se choisit une à une.
#
# Le dossier est l'un de ceux du projet, sous un coffre visible
# (`CoffresDuProjet#dossier!`), la première racine quand aucun n'est nommé.
# Écrire n'est offert que là où `Project#writable_by?` le dit ; la publication
# elle-même lève `ProjectWriteGuarded` au modèle. La liste des abonnés est celle
# que `PostNotification` prévient (les membres humains du projet, moins moi).
class DocumentComposer
  class NotWritable < StandardError; end

  attr_reader :user, :project, :hub, :vault

  def initialize(user, project, hub, vault_id: nil)
    @user = user
    @project = project
    @hub = hub
    @vault = CoffresDuProjet.new(project, hub).dossier!(vault_id)
    raise NotWritable unless project.writable_by?(user)
  end

  def as_json(*)
    {
      project: { id: project.id, name: project.name, hub_id: project.hub_id },
      vault: { id: vault.id, title: vault.title },
      subscribers: (project.notified_members.to_a - [ user ]).map { person(_1) },
      people: project.assignable_users.to_a.reject { _1.id == user.id || _1.ai? }.map { person(_1) }
    }
  end

  private

  def person(u) = { id: u.id, name: u.display_name }
end
