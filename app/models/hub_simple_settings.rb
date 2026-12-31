# v2 (C7) : ce que lisent les réglages simples et les intégrations du hub en
# React (`/app/hub/settings/…`), les jumeaux des écrans v1 :
#
#   • Langue, Finances, Fiscalité, Écran d'accueil, Google Agenda
#     (`HubSettings::{Locale,Finances,Fiscality,WelcomeScreen,GoogleCalendar}Controller`) ;
#   • Nova : savoirs, gabarits de compte rendu et dépôts
#     (`HubSettings::NovaSkillsController`, `HubSettings::NovaSkillReposController`) ;
#   • Jetons API, la vue d'administration (`HubSettings::ApiTokensController`).
#
# Les écritures passent par les routes `/hub_settings/…` qui existaient déjà
# (mêmes méthodes de modèle que l'écran v1), sauf la révocation d'un jeton, qui
# n'avait pas d'API. Tout se lit dans le hub donné ; le contrôleur ne l'appelle
# qu'après la garde admin. Code et clés en anglais, libellés en français.
class HubSimpleSettings
  ROUTES = Rails.application.routes.url_helpers

  attr_reader :hub

  # `welcome_address` : l'adresse publique de l'écran d'accueil, construite par
  # le contrôleur sur l'hôte de la requête (comme `welcome_url` dans la vue v1).
  def initialize(hub:, welcome_address: nil)
    @hub = hub
    @welcome_address = welcome_address
  end

  def simple
    {
      language: {
        current: hub.default_locale,
        choices: I18n.available_locales.map { |l| { key: l.to_s, label: I18n.t("locales.#{l}", default: l.to_s) } }
      },
      finances: finances,
      taxes: taxes,
      google_calendar: {
        enabled: GoogleCalendarSync.enabled?(hub),
        configured: GoogleCalendar::Config.available?,
        missing: GoogleCalendar::Config.missing,
        account: GoogleCalendar::Config.account
      },
      welcome_screen: welcome_screen
    }
  end

  def nova
    local = hub.nova_skills.includes(:meeting_type, :proposed_by, :rich_text_body)
    {
      proposals: local.knowledge.proposed.order(:created_at).map { |s| skill(s) },
      skills: local.knowledge.valid.order(:title).map { |s| skill(s) },
      templates: local.templates.order(:title).map { |s| skill(s) },
      network_skills: NovaSkill.where(hub_id: nil).knowledge.order(:title).map { |s| { id: s.id, title: s.title, usage: s.usage.presence } },
      repos: NovaSkillRepo.where(hub: hub).order(:created_at).map { |r| repo(r) },
      network_repos: NovaSkillRepo.where(hub_id: nil).order(:created_at).map { |r| repo(r) },
      meeting_types: hub.meeting_types.order(:name).map { |t| { id: t.id, name: t.name } },
      max_body: NovaSkill::MAX_BODY
    }
  end

  def api_tokens
    {
      tokens: ApiToken.where(hub: hub).includes(:user).order(created_at: :desc).map { |t| api_token(t) },
      # Les jetons s'émettent dans « Mon compte » v2.
      issue_url: "/app/account/api_tokens"
    }
  end

  def api_token(token)
    {
      id: token.id,
      name: token.name,
      owner: token.user&.full_name,
      scopes: Array(token.scopes),
      created_on: token.created_at.to_date.iso8601,
      last_used: token.last_used_at ? I18n.t("hub_settings.api_tokens.last_used", delay: time_ago(token.last_used_at)) : I18n.t("hub_settings.api_tokens.never_used"),
      revoked: token.revoked_at.present?,
      expired: token.revoked_at.nil? && token.expires_at.present? && token.expires_at <= Time.current
    }
  end

  private

  def finances
    rate = ::Financio::Settings.reference_hourly_rate_cents(hub)
    { safety_months: ::Financio::Settings.for(hub)["safety_months"], hourly_rate: rate && format("%.2f", rate / 100.0).tr(".", ",") }
  end

  # Le tarif kilométrique s'affiche comme à l'écran v1 (« 0,42 ») ; le plafond
  # légal en vigueur dit s'il est dépassé.
  def taxes
    ceiling = VolunteeringScale.km_voiture
    {
      vat_rates: hub.vat_rates_text,
      mileage_rate: format("%.2f", hub.mileage_rate_euros).tr(".", ","),
      mileage_ceiling: ceiling && ceiling.to_s("F").tr(".", ","),
      above_ceiling: ceiling ? VolunteeringScale.rate_above?(hub.mileage_rate_cents) == true : false
    }
  end

  def welcome_screen
    enabled = WelcomeScreen.enabled?(hub)
    {
      enabled: enabled,
      address: enabled ? @welcome_address : nil,
      waiting: WelcomeScreen.pending(hub).map { |u| { id: u.id, name: u.display_name } }
    }
  end

  def skill(skill)
    body = skill.body&.body
    {
      id: skill.id,
      title: skill.title,
      usage: skill.usage.presence,
      kind: skill.kind,
      meeting_type: skill.meeting_type && { id: skill.meeting_type.id, name: skill.meeting_type.name },
      enabled: skill.enabled,
      pending: skill.pending,
      proposed_by: skill.proposed_by&.display_name,
      proposed_on: skill.created_at.to_date.iso8601,
      updated_on: skill.updated_at.to_date.iso8601,
      body_html: body ? body.to_html : "",
      # Le corps tel que l'éditeur le reprend, pièces jointes décrites. Nil quand il porte un
      # élément que l'éditeur ne sait pas garder : il se lit alors tel quel, sans se réécrire.
      body_source_html: (RichBodyWithAttachments.source_html(skill.body) if RichEditor.readable_back_with_attachments?(skill.body))
    }
  end

  def repo(repo)
    { id: repo.id, url: repo.repo_url, enabled: repo.enabled, has_token: repo.access_token.present? }
  end

  def time_ago(moment) = ActionController::Base.helpers.time_ago_in_words(moment)
end
