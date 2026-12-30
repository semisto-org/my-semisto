# v2 (C4) : l'onglet Accès de la fiche d'un contact (`GET /api/v1/my/contacts/:id/access`),
# d'après la maquette « Fiche contact et accès » et les gestes v1 de la fiche
# (`contacts/_detail` : promotion en membre adhérent, prise d'identité).
#
# RÉSERVÉ AUX ADMINS DU HUB, pour une PERSONNE (jamais une organisation) : c'est
# ce que la v1 montrait, et à qui. Le contrôleur garde la porte ; ce modèle ne
# lit que CE hub. D'un compte présent ailleurs, on ne dit rien de plus que ce
# que ce hub gouverne : son adhésion ici, les lentilles attribuées d'ici
# (`InterfaceGrant.gouverne_par`), les projets d'ici.
#
# Le chemin du contact au compte est celui de la v1 : Contact → Member (relié,
# ou retrouvé par e-mail, adresses secondaires comprises) → User.
class ContactAcces
  attr_reader :contact, :hub, :lecteur

  def initialize(contact:, hub:, lecteur:)
    @contact = contact
    @hub = hub
    @lecteur = lecteur
  end

  def membre
    return @membre if defined?(@membre)

    @membre = contact.member || (contact.email.present? ? Member.find_by_any_email(contact.email.downcase) : nil)
  end

  def compte
    return @compte if defined?(@compte)

    @compte = membre&.user || (contact.email.present? ? User.find_by_any_email(contact.email) : nil)
  end

  def adhesion = @adhesion ||= compte && hub.memberships.find_by(user: compte)

  # L'adresse par laquelle on l'invite dans le hub : celle de son compte s'il en
  # a un (sinon `HubInvitation` créerait un second compte), sinon celle du contact.
  def adresse_d_invitation = compte&.email_address.presence || contact.email.presence

  # La v1 n'ouvre My Semisto au nom de quelqu'un que s'il a un e-mail ET un
  # membre RELIÉ (`contact.member`, pas celui retrouvé par e-mail).
  def prise_identite_portail_possible? = contact.email.present? && contact.member.present?

  # 2026-12-22 (Cathy Brizion) : une seule app, qui s'adapte au rôle. Ouvrir en
  # son nom l'ESPACE MEMBRE d'une personne active du hub montrait un menu amputé
  # (ni Agenda ni Projets), ce qui faisait croire qu'elle n'y avait pas accès. Pour
  # une personne active d'ici, c'est donc la prise d'identité d'ÉQUIPE qui s'ouvre :
  # la même que « Prendre l'identité » du réseau, réservée aux superadmins, avec
  # ses refus écrits une fois (`ImpersonationSession.refus`) et son journal.
  def prise_identite_equipe_possible?
    adhesion.present? && lecteur.superadmin? &&
      ImpersonationSession.refus(superadmin: lecteur, target: compte, hub: hub).nil?
  end

  def prise_identite_possible? = prise_identite_equipe_possible? || prise_identite_portail_possible?

  def as_json(*)
    {
      contact: { id: contact.id, nom: contact.display_name, prenom: contact.first_name.presence || contact.display_name },
      my_semisto: my_semisto,
      compte: compte.present?,
      hub: bloc_hub,
      lentilles: InterfaceGrant::GERABLES_DEPUIS_LE_HUB.map { |cle| { cle: cle, libelle: I18n.t("interface.#{cle}") } },
      projets: adhesion ? projets : [],
      projets_ajoutables: adhesion ? projets_ajoutables : [],
      activer: { possible: adresse_d_invitation.present?, nouveau_compte: compte.nil? },
      prise_identite: prise_identite,
      voit: voit
    }
  end

  private

  # `mode` : `team` ouvre l'app de l'équipe à sa place (cet onglet), `member` son
  # espace membre (nouvel onglet). `partielle` : la personne est active ici mais
  # le lecteur n'a que l'espace membre à ouvrir (il n'est pas superadmin) : l'écran
  # le dit, pour que personne ne prenne ce menu réduit pour le sien.
  def prise_identite
    equipe = prise_identite_equipe_possible?
    { possible: prise_identite_possible?, mode: equipe ? "team" : "member",
      partielle: !equipe && adhesion.present? && prise_identite_portail_possible? }
  end

  # `contacts/_portal_toggle` : membre de l'ASBL, à promouvoir, ou sans e-mail.
  def my_semisto
    etat = if contact.email.blank? then "sans_email"
    elsif membre&.asbl_member? then "membre"
    else "promouvoir"
    end
    { etat: etat }
  end

  def bloc_hub
    base = { id: hub.id, nom: hub.name, actif: adhesion.present? }
    return base unless adhesion

    base.merge(membership_id: adhesion.id, user_id: compte.id, role: adhesion.role, projects_access: adhesion.projects_access,
               seul_admin: adhesion.last_admin?,
               moi: compte.id == lecteur.id, lentilles: lentilles_gouvernees)
  end

  def lentilles_gouvernees
    InterfaceGrant::GERABLES_DEPUIS_LE_HUB.select { |cle| InterfaceGrant.gouverne_par(hub, compte, cle) }
  end

  def ses_projets
    @ses_projets ||= hub.projects.where.not(status: "trashed").where(is_template: false)
                        .where(id: ProjectMembership.where(user_id: compte.id).select(:project_id)).order(:name).to_a
  end

  # Ses projets du hub. « Retirer » suit les gardes de l'API des projets
  # (`Api::V1::PeopleController#destroy`) : pas le dernier humain, et pas tant
  # qu'un groupe lié la porte.
  def projets
    roles = ProjectMembership.where(user_id: compte.id, project_id: ses_projets.map(&:id)).pluck(:project_id, :role).to_h
    ses_projets.map do |p|
      porteurs = p.groupes_porteurs(compte).pluck(:name)
      { id: p.id, nom: p.name, url: "/app/projects/#{p.id}", archive: p.status == "archived",
        role: roles[p.id], dernier_humain: p.last_human_member?(compte), groupes: porteurs }
    end
  end

  # Un admin du hub ajoute à N'IMPORTE QUEL projet actif du hub, même sans en
  # être membre : les projets de l'étape « dans quels projets ? » (`HubInvitation.affecter!`).
  def projets_ajoutables
    hub.projects.active.where(is_template: false).where.not(id: ses_projets.map(&:id)).order(:name).map { |p| { id: p.id, nom: p.name } }
  end

  # « Ce que X voit » : l'espace membre, l'application de l'équipe dans ce hub,
  # ses projets (et la lecture des autres projets du hub quand son niveau est
  # « Tous les projets », C0), ses lentilles et les réglages du hub s'il en est admin.
  def voit
    {
      espace_membre: my_semisto[:etat] == "membre",
      application: adhesion.present?,
      admin: adhesion&.admin? || false,
      projets: adhesion ? ses_projets.size : 0,
      projets_lisibles: adhesion ? Project.readable_in_hub(compte, hub).count : 0,
      lentilles: adhesion ? lentilles_gouvernees.map { |cle| I18n.t("interface.#{cle}") } : []
    }
  end
end
