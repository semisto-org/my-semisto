# v2 : « Réglages du hub › Général » en React (`/app/hub/settings`), le jumeau
# de l'accueil v1 `HubSettings::DashboardController#index`. Les tuiles sont les
# entrées de la navigation des réglages (`HubSettingsView#cadre`) ; ce modèle
# dit, pour celles qui en ont un, l'état que la v1 affichait sur sa tuile :
# combien de personnes, la langue, l'écran d'accueil et Google Agenda allumés
# ou éteints, et ce qui attend un geste (bons Semos à remettre, annonces à
# relire, propositions de carnet).
#
# Tout se lit dans le hub donné ; le contrôleur ne l'appelle qu'après la garde
# admin. `attention` marque ce qui attend un geste : le texte le dit déjà, la
# couleur ne fait que le souligner.
class HubSettingsOverview
  attr_reader :hub

  def initialize(hub:)
    @hub = hub
  end

  def as_json(*) = { states: states }

  def states
    {
      "personnes" => state(I18n.t("hub_reglages.etats.personnes", count: hub.memberships.count)),
      "language" => language,
      "welcome_screen" => state(I18n.t(WelcomeScreen.enabled?(hub) ? "welcome.settings.state_on" : "welcome.settings.state_off")),
      "mailboxes" => mailboxes,
      "terranova" => (state(hub.terranova_link.team_name) if hub.terranova_link),
      "google" => state(I18n.t(GoogleCalendarSync.enabled?(hub) ? "google_calendar.etat_allume" : "google_calendar.etat_eteint")),
      "debouches" => waiting(hub.semos_redemptions.pending.count, "hub_settings.semos_outlets.tile_pending"),
      "marketplace" => waiting(hub.marketplace_listings.awaiting_review.count, "marketplace.settings.tile_review"),
      "notebooks" => notebooks
    }.compact
  end

  private

  def state(text, attention: false) = { text: text, attention: attention }

  def waiting(count, key) = count.positive? ? state(I18n.t(key, count: count), attention: true) : nil

  # La langue par son nom (« Français ») ; un code sans nom ne se montre pas.
  def language
    name = I18n.t("locales.#{hub.default_locale}", default: "")
    name.present? ? state(name) : nil
  end

  # A mailbox Google no longer opens comes first: its emails stopped arriving.
  def mailboxes
    lost = hub.mailboxes.where(status: "access_lost").count
    return state(I18n.t("hub_reglages.etats.mailboxes_lost", count: lost), attention: true) if lost.positive?

    active = hub.mailboxes.active.count
    active.positive? ? state(I18n.t("hub_reglages.etats.mailboxes", count: active)) : nil
  end

  # Comme la tuile v1 : une proposition de membre attend un geste et prime ;
  # sinon, les brouillons, sans urgence.
  def notebooks
    proposals = hub.notebooks.pending_proposals.count
    return state(I18n.t("carnets.admin.tile_proposals", count: proposals), attention: true) if proposals.positive?

    drafts = hub.notebooks.drafts.count
    drafts.positive? ? state(I18n.t("carnets.admin.tile_drafts", count: drafts)) : nil
  end
end
