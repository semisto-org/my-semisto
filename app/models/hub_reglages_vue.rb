# v2 (C5) : ce que lisent les Réglages du hub en React (`/app/hub/reglages/…`),
# les jumeaux des écrans v1 `HubSettings::PeopleController#index` et
# `HubSettings::GroupsController#index`.
#
# Tout est lu DANS le hub donné : les personnes par ses adhésions, les groupes
# par `hub.groups`, les projets par `hub.projects`. Le contrôleur ne l'appelle
# qu'après la garde admin.
class HubReglagesVue
  CHEMINS = Rails.application.routes.url_helpers

  attr_reader :hub, :lecteur

  def initialize(hub:, lecteur:)
    @hub = hub
    @lecteur = lecteur
  end

  # La navigation de réglages à gauche (maquette HubReglages), par groupes. Les
  # écrans déjà refaits sont des adresses `/app/…` ; les autres s'ouvrent en v1.
  def cadre
    {
      hub: { id: hub.id, nom: hub.name },
      navigation: [
        groupe("hub", [
          entree("general", CHEMINS.hub_settings_root_path),
          entree("poles", "/app/hub/reglages/poles"),
          entree("outils", "/app/hub/reglages/outils"),
          entree("categories_messages", "/app/hub/reglages/categories-messages"),
          entree("types_reunion", "/app/hub/reglages/types-reunion"),
          entree("projets", "/app/hub/reglages/projets"),
          entree("modeles", "/app/hub/reglages/modeles"),
          entree("modeles_listes", "/app/hub/reglages/modeles-listes"),
          entree("conges", "/app/conges-scolaires")
        ]),
        groupe("personnes", [
          entree("personnes", "/app/hub/reglages/personnes"),
          entree("groupes", "/app/hub/reglages/groupes"),
          entree("reaffecter", CHEMINS.hub_settings_new_reassignment_path)
        ]),
        groupe("semos", [
          entree("debouches", CHEMINS.hub_settings_semos_outlets_path),
          entree("marketplace", CHEMINS.hub_settings_marketplace_path)
        ]),
        groupe("connexions", [
          entree("google", CHEMINS.hub_settings_google_calendar_path),
          entree("jetons", CHEMINS.hub_settings_api_tokens_path),
          entree("exports", CHEMINS.hub_settings_exports_path)
        ])
      ]
    }
  end

  # « Personnes et rôles » : chaque adhésion du hub, ses lentilles gouvernées
  # d'ici, et ce qu'il faut pour inviter puis affecter.
  def personnes
    adhesions = hub.memberships.includes(user: [ :interface_grants, { avatar_attachment: :blob } ])
                   .order("users.first_name", "users.last_name")
    admins = adhesions.count(&:admin?)
    {
      personnes: adhesions.map { |m| personne(m, seul_admin: m.admin? && admins == 1) },
      lentilles: InterfaceGrant::GERABLES_DEPUIS_LE_HUB.map { |cle| { cle: cle, libelle: I18n.t("interface.#{cle}") } },
      projets: projets_affectables,
      # ISC-614 : pendant la période calme, l'invitation crée les comptes sans
      # envoyer d'e-mail ; l'écran le dit avant qu'on invite.
      periode_calme: User.quiet_email_period?
    }
  end

  def personne(membership, seul_admin: membership.last_admin?)
    user = membership.user
    {
      membership_id: membership.id,
      user_id: user.id,
      nom: user.full_name,
      email: user.email_address,
      role: membership.role,
      projects_access: membership.projects_access,
      seul_admin: seul_admin,
      moi: user.id == lecteur.id,
      avatar_url: avatar_url(user),
      vu: vu(user),
      lentilles: InterfaceGrant::GERABLES_DEPUIS_LE_HUB.select { |cle| gouverne?(user, cle) }
    }
  end

  # Les groupes du hub, leurs membres et leurs projets, avec les personnes du hub
  # qu'on peut y ajouter.
  def groupes
    {
      groupes: hub.groups.order(:name).includes(:users, :projects).map do |g|
        { id: g.id, nom: g.name, handle: g.handle,
          membres: g.users.sort_by { |u| [ u.first_name.to_s, u.last_name.to_s ] }.map { |u| personne_courte(u) },
          projets: g.projects.sort_by(&:name).map { |p| { id: p.id, nom: p.name } } }
      end,
      personnes: User.where(id: hub.memberships.select(:user_id)).par_nom.map { |u| personne_courte(u) }
    }
  end

  # Les pôles du hub (créés d'office au premier passage, comme la v1) et leurs
  # règles de contribution au pot commun, de la plus récente à la plus ancienne.
  # Une règle qu'un bilan clôturé a servie ne se retire plus (`retirable`).
  def poles
    hub.ensure_default_poles!
    regles = hub.contribution_rules.includes(:closings).order(effective_from: :desc).group_by(&:pole_id)
    {
      poles: hub.poles.order(:position, :id).map do |p|
        { id: p.id, cle: p.canonical_key, libelle: p.label, actif: p.enabled,
          regles: Array(regles[p.id]).map do |r|
            { id: r.id, taux: r.rate_percent, taux_pole: r.pole_rate_percent, a_partir_du: r.effective_from.iso8601,
              retirable: r.closings.empty? }
          end }
      end
    }
  end

  # Les outils : nom pour les PROCHAINS projets, bascule immédiate dans tout le
  # hub (pour les outils basculables), et ce que la bascule entraîne au-delà
  # du projet, comme la v1.
  def outils
    usage = hub.projects_using_tool_counts
    {
      outils: Tool::KINDS.map do |kind|
        basculable = Tool.togglable_kinds.include?(kind)
        { cle: kind, nom: hub.tool_name_for(kind), nom_defaut: hub.default_tool_name_for(kind),
          nom_personnalise: hub.custom_tool_names[kind].presence,
          basculable: basculable, actif: !hub.tool_disabled?(kind),
          projets: basculable ? usage[kind].to_i : nil,
          consequence: I18n.t("ui.tools_consequence_#{kind}", default: "").presence }
      end
    }
  end

  # Les catégories que porteront les PROCHAINS projets, et les cinq d'origine.
  def categories_messages
    { categories: hub.seed_message_categories, personnalisees: hub.custom_message_categories?,
      origine: MessageCategory.coded_defaults }
  end

  # Les types de réunion, leurs liens utiles (dans l'ordre) et le nombre de
  # réunions qui les portent.
  def types_reunion(hote = nil)
    types = hub.meeting_types.includes(:links).order(:name)
    reunions = ScheduleEntry.where(meeting_type_id: types.map(&:id)).group(:meeting_type_id).count
    {
      types: types.map do |t|
        { id: t.id, nom: t.name, description: t.description.to_s,
          appel_sujets: t.topics_call_enabled, rappel_organisateurs: t.organizer_reminder_enabled,
          reunions: reunions[t.id].to_i, page: "/meeting_types/#{t.id}",
          liens: t.links.map { |l| { id: l.id, libelle: l.label, url: l.url, interne: l.internal?(hote) } } }
      end
    }
  end

  # C6 (partie B) : « Projets du hub », la vue de gouvernance de la v1
  # (`HubSettings::ProjectsController#index`) : les projets ouverts à tout le
  # hub, ceux sur invitation, puis les archivés ; pour chacun ses membres
  # HUMAINS (Nova est membre de tout projet, la compter ferait mentir la page)
  # et ses réglages en un geste. Jamais les modèles.
  def projets
    actifs = hub.projects.active.where(is_template: false).includes(:pole, :members, :project_memberships).order(:name).to_a
    ouverts, invitation = actifs.partition { |p| p.access == "all_access" }
    archives = hub.projects.where(status: "archived", is_template: false).includes(:pole).order(:name)
    {
      ouverts: ouverts.map { |p| projet(p) },
      invitation: invitation.map { |p| projet(p) },
      archives: archives.map { |p| { id: p.id, nom: p.name, page: "/app/projets/#{p.id}", pole: p.pole&.label } }
    }
  end

  # « Modèles de projet » : les modèles actifs et archivés, leurs outils.
  def modeles
    modeles = hub.projects.where(is_template: true, status: %w[active archived]).includes(:tools).order(:name)
    actifs, archives = modeles.partition { |m| m.status == "active" }
    ligne = ->(m) { { id: m.id, nom: m.name, page: "/projects/#{m.id}", outils: m.tools.select(&:enabled).sort_by(&:position).map(&:name) } }
    { modeles: actifs.map(&ligne), archives: archives.map(&ligne) }
  end

  # « Modèles de liste » : chaque modèle, sa description et ses tâches sous la
  # forme qu'on édite d'une traite (une ligne par tâche, « | J+7 » en option).
  def modeles_listes
    {
      modeles: hub.todolist_templates.ordered.includes(:items).map do |t|
        { id: t.id, nom: t.name, description: t.description.to_s, taches: t.items.size, lignes: t.items.map(&:to_line).join("\n") }
      end
    }
  end

  # One row of « Projets » (also the answer of a project role change).
  def projet(p)
    humains = p.members.select(&:human?).sort_by { |u| u.display_name.to_s.downcase }
    roles = p.project_memberships.to_h { |pm| [ pm.user_id, pm.role ] }
    {
      id: p.id, nom: p.name, page: "/app/projets/#{p.id}", reglages_url: CHEMINS.edit_project_path(p), pole: p.pole&.label,
      acces: p.access, membres: humains.map { |u| { id: u.id, nom: u.display_name, role: roles[u.id] } },
      nova_watch: p.nova_watch, suivi_temps: p.time_tracking_enabled,
      # Le QG a déjà son bandeau d'accueil : pas de mise en avant (null).
      mis_en_avant: p.hq? ? nil : p.featured,
      archivable: !(p.hq? || p.builder?)
    }
  end

  private

  def groupe(cle, entrees) = { cle: cle, libelle: I18n.t("hub_reglages.groupes.#{cle}"), entrees: entrees }

  def entree(cle, url) = { cle: cle, libelle: I18n.t("hub_reglages.entrees.#{cle}"), url: url }

  def personne_courte(user) = { user_id: user.id, nom: user.full_name, email: user.email_address }

  # Les projets où l'on met quelqu'un après l'invitation : ACTIFS et non-modèles,
  # comme l'étape v1 « et maintenant, dans quels projets ? ».
  def projets_affectables
    hub.projects.active.where(is_template: false).order(:name).map { |p| { id: p.id, nom: p.name } }
  end

  # Même règle que `InterfaceGrant.gouverne_par`, lue sur les grants déjà chargés.
  def gouverne?(user, cle)
    user.interface_grants.any? do |g|
      g.interface == cle &&
        (InterfaceGrant::GLOBAL_INTERFACES.include?(cle) ? g.hub_id.nil? && g.source_hub_id == hub.id : g.hub_id == hub.id)
    end
  end

  def avatar_url(user)
    return nil unless user.avatar.attached?
    return CHEMINS.rails_blob_path(user.avatar, only_path: true) unless user.avatar.variable?

    CHEMINS.rails_representation_path(user.avatar_variant, only_path: true)
  end

  # « Vu en ligne : il y a 3 jours », comme `last_seen_label` de la v1.
  def vu(user)
    return I18n.t("ui.personne_jamais_vu") if user.last_seen_at.blank?

    I18n.t("ui.personne_vu_en_ligne", time: ActionController::Base.helpers.time_ago_in_words(user.last_seen_at))
  end
end
