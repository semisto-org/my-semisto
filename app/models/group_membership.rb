class GroupMembership < ApplicationRecord
  belongs_to :group
  belongs_to :user

  validates :user_id, uniqueness: { scope: :group_id }

  # ── #1021 (ISC-861) — L'APPARTENANCE EST VIVANTE ────────────────────────────
  #
  # Entrer dans un groupe ouvre TOUS les projets qui lui sont liés ; en sortir
  # referme ceux où la personne n'était là QUE par lui. Une invitée en propre
  # (`direct: true`) et une personne qu'un AUTRE groupe lié porte encore gardent
  # leur accès.
  #
  # Ici et pas dans `HubSettings::GroupsController` : on entre et sort d'un
  # groupe par plusieurs portes — l'écran des Paramètres du hub, l'API, l'import.
  # Une règle écrite dans une seule d'entre elles serait fausse dans les autres.
  # Non-`_commit` à dessein : l'ouverture des accès est ATOMIQUE avec l'entrée.
  after_create  :open_linked_projects
  after_destroy :close_linked_projects

  # ── Le garde du dernier humain, TROISIÈME porte ─────────────────────────────
  #
  # « Un projet ne reste jamais sans membre humain » ne peut pas dépendre de la
  # porte empruntée. `Project#last_human_member?` gardait le retrait individuel
  # et le déliage (web comme API) ; cette sortie-ci passait au travers, et
  # pouvait vider un projet dont ce groupe était la seule source d'humains.
  #
  # Ici et pas dans `HubSettings::GroupsController` — même raison que la
  # réconciliation juste au-dessus : l'import et la console sortent aussi des
  # gens d'un groupe.
  before_destroy :refuse_if_a_project_emptied

  # Les projets auxquels ce groupe donne accès.
  def linked_projects = Project.where(id: ProjectGroup.where(group_id: group_id).select(:project_id))

  # Les projets liés que CETTE sortie viderait de tout humain. Trois raisons de
  # n'en compter aucun, et chacune répare un refus à tort :
  #   • la personne est `direct: true` sur ce projet — elle ne part pas ;
  #   • un AUTRE groupe lié la porte encore — elle ne part pas non plus ;
  #   • quelqu'un d'autre reste — le projet n'est pas vidé.
  def orphaned_projects
    return [] unless user.human?

    linked_projects.select { |project|
      pm = ProjectMembership.find_by(project_id: project.id, user_id: user_id)
      next false if pm.nil? || pm.direct?
      next false if project.holder_groups(user).where.not(id: group_id).exists?

      project.last_human_member?(user)
    }
  end

  private

  def open_linked_projects
    linked_projects.each { |project| ProjectMembership.deriver!(project: project, user: user) }
  end

  # La ligne est déjà supprimée quand ce callback tourne : `remove_if_orphaned!`
  # relit la base et ne compte donc plus ce groupe parmi les porteurs. La cascade
  # (groupe supprimé) passe ici AUSSI, et c'est voulu : supprimer un groupe doit
  # refermer les projets qu'il portait.
  def close_linked_projects
    linked_projects.each { |project| ProjectMembership.remove_if_orphaned!(project: project, user: user) }
  end

  # Le refus NOMME le projet en cause et dit quoi faire — comme le message de
  # retrait nomme les groupes porteurs. Un mur ne rend service à personne.
  #
  # La suppression du groupe ENTIER passe par ici aussi (cascade) : elle est
  # arrêtée en amont par `Group#refuse_if_a_project_emptied`, qui pose le
  # même refus sur le groupe lui-même pour que l'écran ait un message à rendre.
  def refuse_if_a_project_emptied
    return if (orphaned = orphaned_projects).empty?

    errors.add(:base, I18n.t("errors.group_membership.last_human",
                             name: user.display_name,
                             projects: orphaned.map(&:name).to_sentence))
    throw :abort
  end
end
