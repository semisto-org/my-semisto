# 2026-10-28 — UN MODÉRATEUR DE LA MARKETPLACE d'un hub (Michael). Un membre,
# désigné par les admins dans Réglages › Marketplace, qui relit les annonces :
# il les valide (badge « Validée », récompense de l'auteur) ou les retire, avec
# un motif envoyé à l'auteur. Les admins du hub modèrent aussi, sans être
# désignés.
class MarketplaceModerator < ApplicationRecord
  belongs_to :hub
  scope_regime :hub # ISC-204
  belongs_to :member

  validates :member_id, uniqueness: { scope: :hub_id }

  def self.members_for(hub)
    Member.where(id: where(hub: hub).select(:member_id)).order(Arel.sql("lower(coalesce(name, email))"))
  end

  # Remplace les modérateurs du hub par ces membres (du hub seulement).
  def self.assign!(hub, member_ids)
    wanted = Notebook.author_candidates(hub).where(id: Array(member_ids).compact_blank).pluck(:id)
    transaction do
      where(hub: hub).where.not(member_id: wanted).delete_all
      wanted.each { |id| find_or_create_by!(hub: hub, member_id: id) }
    end
  end

  # Les hubs que ce membre modère : ceux où il est désigné, et ceux qu'il administre.
  def self.hub_ids_for(member)
    return [] unless member
    (where(member: member).pluck(:hub_id) + NotebookTeamMember.admin_hub_ids(member)).uniq
  end

  def self.moderates?(member, hub) = member.present? && hub.present? && hub_ids_for(member).include?(hub.id)
end
