# v2 : « Les personnes du projet » (`projects/people#show` en v1), pour l'app
# React. Le projet se résout comme son accueil (`AccueilDuProjet.trouver`).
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
class PersonnesDuProjet
  attr_reader :user, :projet, :hub

  def initialize(user, projet)
    @user = user
    @projet = projet
    @hub = projet.hub
  end

  def as_json(*)
    {
      projet: { id: projet.id, name: projet.name, hub_id: projet.hub_id, access: projet.access, hq: projet.hq? },
      membres: membres,
      mes_notifications: adhesions.find { |a| a.user_id == user.id }&.notify,
      peut_ajouter: peut_ajouter?,
      admin_du_hub: admin_du_hub?,
      candidats: peut_ajouter? ? candidats : [],
      admins_du_hub: admin_du_hub? ? [] : admins_du_hub,
      # Les groupes du hub (grille de `projects/people#show`) : lecture pour qui
      # voit l'écran, gestes (créer, lier, délier) pour les admins du hub.
      groupes_du_hub: groupes_du_hub,
      peut_gerer_groupes: admin_du_hub?,
      # La bascule d'accès de la phrase « Ce projet est… » : admin du hub, jamais
      # le QG ni le Builder (`Project#force_hq_all_access`).
      peut_changer_acces: peut_changer_acces?
    }
  end

  private

  def admin_du_hub? = @admin_du_hub ||= Membership.exists?(user_id: user.id, hub_id: hub.id, role: "admin")

  def peut_changer_acces? = admin_du_hub? && !(projet.hq? || projet.builder?)

  def muets = @muets ||= user.muted_user_ids.to_set

  def peut_ajouter? = !projet.read_only_for?(user)

  def adhesions = @adhesions ||= projet.project_memberships.includes(:user).to_a

  def membres
    lies = projet.project_groups.pluck(:group_id).to_set
    groupes = hub.groups.where(id: lies).preload(:users).to_a
    admins_hub = hub.memberships.where(role: "admin").pluck(:user_id).to_set
    adhesions.map(&:user).select(&:human?).sort_by { |u| [ u.first_name.to_s, u.last_name.to_s ] }.map do |u|
      pm = adhesions.find { |a| a.user_id == u.id }
      porteurs = groupes.select { |g| g.users.any? { |m| m.id == u.id } }.sort_by(&:name)
      moi = u.id == user.id
      {
        id: u.id, name: u.full_name, email: u.email_address, role: pm.role, createur: projet.creator_id == u.id, moi: moi,
        admin_hub: admins_hub.include?(u.id),
        # Ma sourdine sur cette personne (« Shhh », v1 `mutes`) ; jamais sur moi.
        sourdine: !moi && muets.include?(u.id),
        # Les groupes liés qui portent l'accès : l'admin du hub sort la personne
        # de l'un d'eux (DELETE /hub_settings/groups/{id}/members/{user_id}).
        groupes: porteurs.map { |g| { id: g.id, name: g.name } },
        # Pourquoi le retrait n'est pas possible, s'il ne l'est pas (nil sinon).
        retrait: motif_de_retrait(u, moi, porteurs)
      }
    end
  end

  # Même lecture que `Api::V1::Projects::GroupsController#index` et que la grille
  # de la v1 : lié ou non, et « combien de ses personnes sont ici PAR ce groupe »
  # (les appartenances dérivées, pas celles invitées en propre).
  def groupes_du_hub
    lies = projet.project_groups.pluck(:group_id).to_set
    derivees = projet.project_memberships.derivees.pluck(:user_id).to_set
    du_hub = hub.memberships.pluck(:user_id).to_set
    hub.groups.order(:name).preload(:users).map do |g|
      humains = g.users.select { |u| u.human? && du_hub.include?(u.id) }
      {
        id: g.id, name: g.name, handle: g.handle, lie: lies.include?(g.id),
        membres: humains.size, derives_ici: humains.count { |u| derivees.include?(u.id) },
        apercu: humains.sort_by { |u| [ u.first_name.to_s, u.last_name.to_s ] }.first(6).map(&:full_name)
      }
    end
  end

  def motif_de_retrait(personne, moi, porteurs)
    return "not_allowed" unless moi || admin_du_hub?
    # v1 : le·la propriétaire ne se voit jamais proposer « Retirer » par un autre.
    return "owner" if !moi && projet.creator_id == personne.id
    return "last_member" if projet.last_human_member?(personne)
    return "last_project_admin" if projet.last_human_admin?(personne)
    return "carried_by_groups" if porteurs.any?

    nil
  end

  def candidats
    hub.users.where.not(id: projet.member_ids).where(kind: "human").par_nom.map { |u| { id: u.id, name: u.full_name } }
  end

  def admins_du_hub
    hub.users.where(kind: "human").where(id: hub.memberships.where(role: "admin").select(:user_id)).par_nom
       .map { |u| { id: u.id, name: u.full_name } }
  end
end
