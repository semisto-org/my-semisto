# #1021 (ISC-860/861) — UN GROUPE S'AJOUTE AU PROJET, et l'appartenance reste
# VIVANTE : entrer dans le groupe ouvre les projets qui lui sont liés, en sortir
# les referme — mais seulement ceux où la personne n'était là QUE par lui.
#
# Deux règles portent tout le reste, et elles vivent ICI, au modèle :
#
#   • **on matérialise, on ne calcule pas.** Lier PRODUIT des `ProjectMembership`
#     dérivées (`direct: false`) ; délier RETIRE celles que plus aucun groupe lié
#     ne porte. `project.members` continue de dire la vérité sans qu'aucun de ses
#     88 appelants ne change, et une personne arrivée par groupe reçoit tout ce
#     qu'une `ProjectMembership` porte : l'abonnement aux salons, l'étoile, ses
#     notifications, sa dernière visite.
#
#   • **jamais dans un seul contrôleur.** On entre et sort d'un groupe par
#     plusieurs portes — l'écran des Paramètres du hub, l'API, l'import. Une
#     règle écrite dans une seule d'entre elles serait fausse dans les autres
#     (leçon spine, #1021 §« la réconciliation vit au MODÈLE »).
class ProjectGroup < ApplicationRecord
  belongs_to :project
  belongs_to :group

  validates :group_id, uniqueness: { scope: :project_id }
  validate :meme_hub

  # Le garde du dernier humain, côté groupe (#814 en est l'original côté
  # personne) : délier ne peut pas laisser un projet SANS AUCUN membre humain.
  # Un projet orphelin `invite_only` n'est plus joignable que par un admin du
  # hub, et personne ne sait qu'il existe.
  before_destroy :refuser_si_le_projet_se_viderait

  # Non-`_commit` À DESSEIN : la matérialisation est ATOMIQUE avec la liaison.
  # Un `after_create_commit` laisserait exister, le temps d'une transaction, un
  # lien qui n'ouvre encore aucun accès — et un rollback laisserait des accès
  # sans lien.
  after_create  :materialiser_les_acces
  after_destroy :retirer_les_acces_orphelins

  # Lier — IDEMPOTENT : lier deux fois ne duplique rien et ne lève pas.
  def self.lier!(project:, group:) = find_or_create_by!(project: project, group: group)

  # Les personnes que ce lien apporte. Nova est ignorée par toute la mécanique
  # de groupe, comme elle l'est déjà par l'abonnement aux salons : elle est
  # membre de CHAQUE projet et ne lit aucune notification.
  def apportes = group.users.reject(&:ai?)

  # Ceux qui PARTIRAIENT si l'on déliait : leur accès est dérivé et aucun AUTRE
  # groupe lié ne les porte. Une membership directe ne bouge jamais.
  def humains_qui_partiraient
    apportes.select { |user|
      pm = ProjectMembership.find_by(project_id: project_id, user_id: user.id)
      next false if pm.nil? || pm.direct?

      project.groupes_porteurs(user).where.not(id: group_id).empty?
    }.select(&:human?)
  end

  # Délier ce groupe laisserait-il le projet SANS AUCUN MEMBRE HUMAIN ? La
  # question est posée ici, une fois, et sert les deux gardes : celui du déliage
  # (juste en dessous) et celui de la suppression du groupe entier (`Group`).
  def viderait_le_projet?
    (project.members.select(&:human?).map(&:id) - humains_qui_partiraient.map(&:id)).empty?
  end

  private

  def materialiser_les_acces
    apportes.each { |user| ProjectMembership.deriver!(project: project, user: user) }
  end

  def retirer_les_acces_orphelins
    # Le lien est déjà supprimé quand ce callback tourne : `retirer_si_orpheline!`
    # relit la base et ne voit donc plus ce groupe parmi les porteurs.
    return if destroyed_by_association # cascade (projet purgé, groupe supprimé)

    apportes.each { |user| ProjectMembership.retirer_si_orpheline!(project: project, user: user) }
  end

  # Isolation stricte inter-hubs (ISC-204) : un groupe d'un autre hub n'entre
  # pas dans un projet, même par l'API ou par l'import. La règle est au MODÈLE —
  # les contrôleurs partent déjà du hub courant, ce validateur ferme la porte
  # que personne ne devrait pouvoir pousser.
  def meme_hub
    return if group.nil? || project.nil?

    errors.add(:group, :invalid) unless group.hub_id == project.hub_id
  end

  def refuser_si_le_projet_se_viderait
    return if destroyed_by_association
    return unless viderait_le_projet?

    errors.add(:base, I18n.t("errors.project_group.last_human"))
    throw :abort
  end
end
