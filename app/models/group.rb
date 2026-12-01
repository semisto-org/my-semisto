# A named, hub-scoped set of users that can be @mentioned at once (ISC-46).
class Group < ApplicationRecord
  belongs_to :hub
  scope_regime :hub # ISC-204
  has_many :group_memberships, dependent: :destroy
  has_many :users, through: :group_memberships
  # #1021 (ISC-860) — les projets auxquels ce groupe donne accès. Déclarée AVANT
  # `group_memberships` serait tentant pour l'ordre de cascade ; inutile ici :
  # les deux chemins de suppression convergent (voir GroupMembership).
  has_many :project_groups, dependent: :destroy
  has_many :projects, through: :project_groups

  validates :name, presence: true, uniqueness: { scope: :hub_id }

  # #1021 — supprimer le groupe ENTIER, c'est délier tous ses projets d'un coup :
  # le garde du dernier humain vaut donc ici aussi. `prepend: true` le fait
  # passer AVANT les cascades `dependent: :destroy` déclarées plus haut — sans
  # quoi c'est une `GroupMembership` qui refuserait, et l'écran n'aurait aucun
  # message à rendre (les erreurs d'un enfant ne remontent pas au parent).
  before_destroy :refuser_si_un_projet_se_vidait, prepend: true

  # Handle used in @group mentions, e.g. "Cercle Design" -> @cercle-design.
  def handle = name.parameterize

  # #874 — ajouter UN LOT de personnes, pas une. La recherche part des membres
  # du HUB du groupe : un id d'un autre hub ne ressort tout simplement pas. Pas
  # de tout-ou-rien — on ajoute ce qui est ajoutable et l'on rend ce qui ne
  # l'était pas (`inconnus`), pour que l'appelant le NOMME. `find_or_create_by!`
  # rend le geste idempotent. Une seule écriture pour l'écran des Réglages et
  # l'API (`POST /api/v1/hub_settings/groups/{id}/members`).
  Lot = Struct.new(:demandes, :trouves, :inconnus, keyword_init: true)

  def ajouter_membres!(user_ids)
    demandes = Array(user_ids).map(&:to_s).reject(&:blank?).uniq
    trouves = hub.users.where(id: demandes).to_a
    trouves.each { |u| group_memberships.find_or_create_by!(user: u) }
    Lot.new(demandes: demandes, trouves: trouves, inconnus: demandes - trouves.map { |u| u.id.to_s })
  end

  private

  def refuser_si_un_projet_se_vidait
    orphelins = project_groups.select(&:viderait_le_projet?).map { |pg| pg.project.name }
    return if orphelins.empty?

    errors.add(:base, I18n.t("errors.group.last_human", projects: orphelins.to_sentence))
    throw :abort
  end
end
