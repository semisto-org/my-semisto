# v2 (C4) : l'onglet Accès de la fiche d'un contact (`GET /api/v1/my/contacts/:id/access`),
# d'après la maquette « Fiche contact et accès » et les gestes v1 de la fiche
# (`contacts/_detail` : promotion en membre adhérent, prise d'identité).
#
# RÉSERVÉ AUX ADMINS DU HUB, pour une PERSONNE (jamais une organisation) : c'est
# ce que la v1 montrait, et à qui. Le contrôleur garde la porte ; ce modèle ne
# lit que CE hub. D'un compte présent ailleurs, on ne dit rien de plus que ce
# que ce hub gouverne : son adhésion ici, les lentilles attribuées d'ici
# (`InterfaceGrant.governed_by`), les projets d'ici.
#
# Le chemin du contact au compte est celui de la v1 : Contact → Member (relié,
# ou retrouvé par e-mail, adresses secondaires comprises) → User.
class ContactAccess
  attr_reader :contact, :hub, :reader

  def initialize(contact:, hub:, reader:)
    @contact = contact
    @hub = hub
    @reader = reader
  end

  def member
    return @member if defined?(@member)

    @member = contact.member || (contact.email.present? ? Member.find_by_any_email(contact.email.downcase) : nil)
  end

  def account
    return @account if defined?(@account)

    @account = member&.user || (contact.email.present? ? User.find_by_any_email(contact.email) : nil)
  end

  def membership = @membership ||= account && hub.memberships.find_by(user: account)

  # L'adresse par laquelle on l'invite dans le hub : celle de son compte s'il en
  # a un (sinon `HubInvitation` créerait un second compte), sinon celle du contact.
  def invitation_address = account&.email_address.presence || contact.email.presence

  # La v1 n'ouvre My Semisto au nom de quelqu'un que s'il a un e-mail ET un
  # membre RELIÉ (`contact.member`, pas celui retrouvé par e-mail).
  def possible_portal_impersonation? = contact.email.present? && contact.member.present?

  # 2026-12-22 (Cathy Brizion) : une seule app, qui s'adapte au rôle. Ouvrir en
  # son nom l'ESPACE MEMBRE d'une personne active du hub montrait un menu amputé
  # (ni Agenda ni Projets), ce qui faisait croire qu'elle n'y avait pas accès. Pour
  # une personne active d'ici, c'est donc la prise d'identité d'ÉQUIPE qui s'ouvre :
  # la même que « Prendre l'identité » du réseau, réservée aux superadmins, avec
  # ses refus écrits une fois (`ImpersonationSession.refus`) et son journal.
  def possible_team_impersonation?
    membership.present? && reader.superadmin? &&
      ImpersonationSession.refusal(superadmin: reader, target: account, hub: hub).nil?
  end

  def possible_impersonation? = possible_team_impersonation? || possible_portal_impersonation?

  def as_json(*)
    {
      contact: { id: contact.id, name: contact.display_name, first_name: contact.first_name.presence || contact.display_name },
      my_semisto: my_semisto,
      account: account.present?,
      hub: hub_block,
      lenses: InterfaceGrant::MANAGEABLE_FROM_HUB.map { |key| { key: key, label: I18n.t("interface.#{key}") } },
      projects: membership ? projects : [],
      addable_projects: membership ? addable_projects : [],
      enable: { possible: invitation_address.present?, new_account: account.nil? },
      impersonation: impersonation,
      sees: sees
    }
  end

  private

  # `mode` : `team` ouvre l'app de l'équipe à sa place (cet onglet), `member` son
  # espace membre (nouvel onglet). `partielle` : la personne est active ici mais
  # le lecteur n'a que l'espace membre à ouvrir (il n'est pas superadmin) : l'écran
  # le dit, pour que personne ne prenne ce menu réduit pour le sien.
  def impersonation
    team = possible_team_impersonation?
    { possible: possible_impersonation?, mode: team ? "team" : "member",
      partielle: !team && membership.present? && possible_portal_impersonation? }
  end

  # `contacts/_portal_toggle` : membre de l'ASBL, à promouvoir, ou sans e-mail.
  def my_semisto
    state = if contact.email.blank? then "sans_email"
    elsif member&.asbl_member? then "membre"
    else "promouvoir"
    end
    { state: state }
  end

  def hub_block
    base = { id: hub.id, name: hub.name, active: membership.present? }
    return base unless membership

    base.merge(membership_id: membership.id, user_id: account.id, role: membership.role, projects_access: membership.projects_access,
               only_admin: membership.last_admin?,
               me: account.id == reader.id, lenses: governed_lenses)
  end

  def governed_lenses
    InterfaceGrant::MANAGEABLE_FROM_HUB.select { |key| InterfaceGrant.governed_by(hub, account, key) }
  end

  def their_projects
    @their_projects ||= hub.projects.where.not(status: "trashed").where(is_template: false)
                        .where(id: ProjectMembership.where(user_id: account.id).select(:project_id)).order(:name).to_a
  end

  # Ses projets du hub. « Retirer » suit les gardes de l'API des projets
  # (`Api::V1::PeopleController#destroy`) : pas le dernier humain, et pas tant
  # qu'un groupe lié la porte.
  def projects
    roles = ProjectMembership.where(user_id: account.id, project_id: their_projects.map(&:id)).pluck(:project_id, :role).to_h
    their_projects.map do |p|
      holders = p.holder_groups(account).pluck(:name)
      { id: p.id, name: p.name, url: "/app/projects/#{p.id}", archive: p.status == "archived",
        role: roles[p.id], last_human: p.last_human_member?(account), groups: holders }
    end
  end

  # Un admin du hub ajoute à N'IMPORTE QUEL projet actif du hub, même sans en
  # être membre : les projets de l'étape « dans quels projets ? » (`HubInvitation.affecter!`).
  def addable_projects
    hub.projects.active.where(is_template: false).where.not(id: their_projects.map(&:id)).order(:name).map { |p| { id: p.id, name: p.name } }
  end

  # « Ce que X voit » : l'espace membre, l'application de l'équipe dans ce hub,
  # ses projets (et la lecture des autres projets du hub quand son niveau est
  # « Tous les projets », C0), ses lentilles et les réglages du hub s'il en est admin.
  def sees
    {
      member_space: my_semisto[:state] == "membre",
      application: membership.present?,
      admin: membership&.admin? || false,
      projects: membership ? their_projects.size : 0,
      readable_projects: membership ? Project.readable_in_hub(account, hub).count : 0,
      lenses: membership ? governed_lenses.map { |key| I18n.t("interface.#{key}") } : []
    }
  end
end
