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
          entree("language", "/app/hub/settings/language"),
          entree("finances", "/app/hub/settings/finances"),
          entree("taxes", "/app/hub/settings/taxes"),
          entree("finance_categories", "/app/administratif/categories"),
          entree("poles", CHEMINS.hub_settings_poles_path),
          entree("categories_messages", CHEMINS.hub_settings_message_categories_path),
          entree("types_reunion", CHEMINS.hub_settings_meeting_types_path),
          entree("modeles", CHEMINS.hub_settings_templates_path),
          entree("conges", "/app/conges-scolaires")
        ]),
        groupe("personnes", [
          entree("personnes", "/app/hub/reglages/personnes"),
          entree("groupes", "/app/hub/reglages/groupes"),
          entree("welcome_screen", "/app/hub/settings/welcome-screen"),
          entree("reaffecter", CHEMINS.hub_settings_new_reassignment_path)
        ]),
        groupe("semos", [
          entree("debouches", CHEMINS.hub_settings_semos_outlets_path),
          entree("marketplace", CHEMINS.hub_settings_marketplace_path)
        ]),
        groupe("connexions", [
          entree("google", "/app/hub/settings/google-calendar"),
          entree("nova", "/app/hub/settings/nova"),
          entree("jetons", "/app/hub/settings/api-tokens"),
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
