# 2026-10-23 — L'ÉQUIPE ÉDITORIALE des carnets d'un hub (Michael) : des
# RELECTEURS (un binôme) qui valident les sujets et les manuscrits, et un
# GRAPHISTE qui met en forme et publie. Des membres, choisis par les admins
# dans Réglages › Carnets › Équipe éditoriale ; ils travaillent dans l'atelier
# de My Semisto, sans droits d'admin.
class NotebookTeamMember < ApplicationRecord
  self.table_name = "carnet_team_members" # the column and table names stay as they were
  ROLES = %w[reviewer designer].freeze

  belongs_to :hub
  scope_regime :hub # ISC-204
  belongs_to :member

  validates :role, inclusion: { in: ROLES }
  validates :member_id, uniqueness: { scope: %i[hub_id role] }

  scope :reviewers, -> { where(role: "reviewer") }
  scope :designers, -> { where(role: "designer") }

  def self.members_for(hub, role)
    Member.where(id: where(hub: hub, role: role).select(:member_id)).order(Arel.sql("lower(coalesce(name, email))"))
  end

  # Remplace l'équipe d'un rôle par ces membres (du hub seulement).
  def self.assign!(hub, role, member_ids)
    wanted = Notebook.author_candidates(hub).where(id: Array(member_ids).compact_blank).pluck(:id)
    transaction do
      where(hub: hub, role: role).where.not(member_id: wanted).delete_all
      wanted.each { |id| find_or_create_by!(hub: hub, role: role, member_id: id) }
    end
  end

  # Qui prévenir pour un rôle : [[email, nom]…]. Sans équipe désignée pour ce
  # rôle, les admins du hub — une proposition ne reste jamais sans lecteur.
  def self.recipients(hub, role)
    team = members_for(hub, role).where.not(email: [ nil, "" ]).map { [ _1.email, _1.display_name ] }
    return team if team.any?
    hub.memberships.where(role: "admin").includes(:user).filter_map do |m|
      [ m.user.email_address, m.user.try(:full_name).presence || m.user.email_address ] if m.user&.email_address.present?
    end
  end

  # Les hubs dont ce membre ouvre l'atelier : ceux où il tient un rôle
  # éditorial, et ceux qu'il administre (les admins y ont les deux rôles).
  def self.workshop_hub_ids(member)
    return [] unless member
    (where(member: member).pluck(:hub_id) + admin_hub_ids(member)).uniq
  end

  def self.admin_hub_ids(member)
    user = member&.user
    user ? user.memberships.where(role: "admin").order(:id).pluck(:hub_id) : []
  end

  # Ce membre a-t-il ce rôle dans ce hub ?
  def self.role?(hub, member, role) = member.present? && exists?(hub: hub, member: member, role: role)
end
