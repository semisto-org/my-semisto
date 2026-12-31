# v2 : « Les personnes du projet » (`projects/people#show` en v1), pour l'app
# React. Le projet se résout comme son accueil (`ProjectHome.trouver`).
#
# Aucune règle n'est réécrite ici, chaque droit est lu là où la v1 le lit :
#   · ajouter une personne du hub : écrire le projet (`Project#writable_by?`,
#     la porte de `ProjectMembershipsController#create` et de
#     `POST /projects/:id/people`) ;
#   · inviter par e-mail et changer le rôle dans le projet : admin du hub
#     (`projects/people#create`, `update_project_role` de #122) ;
#   · retirer quelqu'un d'autre : admin du hub ; se retirer soi-même : tout
#     membre. Les gardes du modèle (dernier humain, dernier admin du projet,
#     accès porté par un groupe) sont dites d'avance par personne, pour que
#     l'écran ne propose pas un geste que le serveur refusera ;
#   · le·la propriétaire (créateur du projet) n'est jamais proposé·e au retrait
#     par un autre, comme en v1 (`projects/people#show`) ; il·elle peut se
#     retirer soi-même ;
#   · qui est admin du HUB est dit à part (`admin_hub`) : le rôle montré est
#     celui du projet (C0, #122), le rôle hub se change dans les réglages du hub ;
#   · mes notifications pour ce projet (`ProjectMembership#notify`) ;
#   · qui n'est pas admin du hub lit à qui demander (#1283), sans Nova.
# Nova n'est jamais listée : elle est membre de tout projet.
class ProjectPeople
  attr_reader :user, :project, :hub

  def initialize(user, project)
    @user = user
    @project = project
    @hub = project.hub
  end

  def as_json(*)
    {
      project: { id: project.id, name: project.name, hub_id: project.hub_id, access: project.access, hq: project.hq? },
      members: members,
      my_notifications: memberships.find { |a| a.user_id == user.id }&.notify,
      can_add: can_add?,
      hub_admin: hub_admin?,
      candidates: can_add? ? candidates : [],
      hub_admins: hub_admin? ? [] : hub_admins,
      # Les groupes du hub (grille de `projects/people#show`) : lecture pour qui
      # voit l'écran, gestes (créer, lier, délier) pour les admins du hub.
      hub_groups: hub_groups,
      can_manage_groups: hub_admin?,
      # La bascule d'accès de la phrase « Ce projet est… » : admin du hub, jamais
      # le QG ni le Builder (`Project#force_hq_all_access`).
      can_change_access: can_change_access?
    }
  end

  private

  def hub_admin? = @hub_admin ||= Membership.exists?(user_id: user.id, hub_id: hub.id, role: "admin")

  def can_change_access? = hub_admin? && !project.hq?

  def muted = @muted ||= user.muted_user_ids.to_set

  def can_add? = !project.read_only_for?(user)

  def memberships = @memberships ||= project.project_memberships.includes(:user).to_a

  def members
    linked = project.project_groups.pluck(:group_id).to_set
    groups = hub.groups.where(id: linked).preload(:users).to_a
    admins_hub = hub.memberships.where(role: "admin").pluck(:user_id).to_set
    memberships.map(&:user).select(&:human?).sort_by { |u| [ u.first_name.to_s, u.last_name.to_s ] }.map do |u|
      pm = memberships.find { |a| a.user_id == u.id }
      holders = groups.select { |g| g.users.any? { |m| m.id == u.id } }.sort_by(&:name)
      me = u.id == user.id
      {
        id: u.id, name: u.full_name, email: u.email_address, role: pm.role, creator: project.creator_id == u.id, me: me,
        admin_hub: admins_hub.include?(u.id),
        # Ma sourdine sur cette personne (« Shhh », v1 `mutes`) ; jamais sur moi.
        mute: !me && muted.include?(u.id),
        # Les groupes liés qui portent l'accès : l'admin du hub sort la personne
        # de l'un d'eux (DELETE /hub_settings/groups/{id}/members/{user_id}).
        groups: holders.map { |g| { id: g.id, name: g.name } },
        # Pourquoi le retrait n'est pas possible, s'il ne l'est pas (nil sinon).
        removal: removal_reason(u, me, holders)
      }
    end
  end

  # Même lecture que `Api::V1::Projects::GroupsController#index` et que la grille
  # de la v1 : lié ou non, et « combien de ses personnes sont ici PAR ce groupe »
  # (les appartenances dérivées, pas celles invitées en propre).
  def hub_groups
    linked = project.project_groups.pluck(:group_id).to_set
    derived = project.project_memberships.derived.pluck(:user_id).to_set
    of_the_hub = hub.memberships.pluck(:user_id).to_set
    hub.groups.order(:name).preload(:users).map do |g|
      humans = g.users.select { |u| u.human? && of_the_hub.include?(u.id) }
      {
        id: g.id, name: g.name, handle: g.handle, linked: linked.include?(g.id),
        members: humans.size, drifted_here: humans.count { |u| derived.include?(u.id) },
        preview: humans.sort_by { |u| [ u.first_name.to_s, u.last_name.to_s ] }.first(6).map(&:full_name)
      }
    end
  end

  def removal_reason(person, me, holders)
    return "not_allowed" unless me || hub_admin?
    # v1 : le·la propriétaire ne se voit jamais proposer « Retirer » par un autre.
    return "owner" if !me && project.creator_id == person.id
    return "last_member" if project.last_human_member?(person)
    return "last_project_admin" if project.last_human_admin?(person)
    return "carried_by_groups" if holders.any?

    nil
  end

  def candidates
    hub.users.where.not(id: project.member_ids).where(kind: "human").by_name.map { |u| { id: u.id, name: u.full_name } }
  end

  def hub_admins
    hub.users.where(kind: "human").where(id: hub.memberships.where(role: "admin").select(:user_id)).by_name
       .map { |u| { id: u.id, name: u.full_name } }
  end
end
