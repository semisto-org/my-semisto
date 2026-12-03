# v2 (C7) : ce que lisent les réglages simples et les intégrations du hub en
# React (`/app/hub/reglages/…`), les jumeaux des écrans v1 :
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
# qu'après la garde admin.
class HubReglagesSimples
  CHEMINS = Rails.application.routes.url_helpers

  attr_reader :hub

  # `adresse_accueil` : l'adresse publique de l'écran d'accueil, construite par
  # le contrôleur sur l'hôte de la requête (comme `welcome_url` dans la vue v1).
  def initialize(hub:, adresse_accueil: nil)
    @hub = hub
    @adresse_accueil = adresse_accueil
  end

  def simples
    {
      langue: {
        actuelle: hub.default_locale,
        choix: I18n.available_locales.map { |l| { cle: l.to_s, libelle: I18n.t("locales.#{l}", default: l.to_s) } }
      },
      finances: finances,
      fiscalite: fiscalite,
      google: {
        allume: GoogleCalendarSync.enabled?(hub),
        configure: GoogleCalendar::Config.available?,
        manque: GoogleCalendar::Config.missing,
        compte: GoogleCalendar::Config.account
      },
      accueil: accueil
    }
  end

  def nova
    locaux = hub.nova_skills.includes(:meeting_type, :proposed_by, :rich_text_body)
    {
      propositions: locaux.savoirs.proposes.order(:created_at).map { |s| savoir(s) },
      savoirs: locaux.savoirs.valides.order(:title).map { |s| savoir(s) },
      gabarits: locaux.gabarits.order(:title).map { |s| savoir(s) },
      globaux: NovaSkill.where(hub_id: nil).savoirs.order(:title).map { |s| { id: s.id, titre: s.title, usage: s.usage.presence } },
      depots: NovaSkillRepo.where(hub: hub).order(:created_at).map { |r| depot(r) },
      depots_globaux: NovaSkillRepo.where(hub_id: nil).order(:created_at).map { |r| depot(r) },
      types_reunion: hub.meeting_types.order(:name).map { |t| { id: t.id, nom: t.name } },
      max_corps: NovaSkill::MAX_BODY
    }
  end

  def jetons
    {
      jetons: ApiToken.where(hub: hub).includes(:user).order(created_at: :desc).map { |t| jeton(t) },
      emettre_url: CHEMINS.api_tokens_account_path
    }
  end

  def jeton(token)
    {
      id: token.id,
      nom: token.name,
      personne: token.user&.full_name,
      scopes: Array(token.scopes),
      cree_le: token.created_at.to_date.iso8601,
      dernier_usage: token.last_used_at ? I18n.t("hub_settings.api_tokens.last_used", delay: duree(token.last_used_at)) : I18n.t("hub_settings.api_tokens.never_used"),
      revoque: token.revoked_at.present?,
      expire: token.revoked_at.nil? && token.expires_at.present? && token.expires_at <= Time.current
    }
  end

  private

  def finances
    taux = ::Financio::Settings.reference_hourly_rate_cents(hub)
    { mois_securite: ::Financio::Settings.for(hub)["safety_months"], taux_horaire: taux && format("%.2f", taux / 100.0).tr(".", ",") }
  end

  # Le tarif kilométrique s'affiche comme à l'écran v1 (« 0,42 ») ; le plafond
  # légal en vigueur dit s'il est dépassé.
  def fiscalite
    plafond = BaremeVolontariat.km_voiture
    {
      taux_tva: hub.vat_rates_text,
      tarif_km: format("%.2f", hub.mileage_rate_euros).tr(".", ","),
      plafond_km: plafond && plafond.to_s("F").tr(".", ","),
      au_dessus_du_plafond: plafond ? BaremeVolontariat.tarif_au_dessus?(hub.mileage_rate_cents) == true : false
    }
  end

  def accueil
    allume = WelcomeScreen.enabled?(hub)
    {
      allume: allume,
      adresse: allume ? @adresse_accueil : nil,
      en_attente: WelcomeScreen.pending(hub).map { |u| { id: u.id, nom: u.display_name } }
    }
  end

  def savoir(skill)
    corps = skill.body&.body
    {
      id: skill.id,
      titre: skill.title,
      usage: skill.usage.presence,
      kind: skill.kind,
      type_reunion: skill.meeting_type && { id: skill.meeting_type.id, nom: skill.meeting_type.name },
      actif: skill.enabled,
      propose: skill.pending,
      propose_par: skill.proposed_by&.display_name,
      propose_le: skill.created_at.to_date.iso8601,
      modifie_le: skill.updated_at.to_date.iso8601,
      corps_html: corps ? corps.to_html : "",
      # Une pièce jointe dans le corps : cet écran ne sait pas la garder, on
      # l'édite alors dans l'ancienne interface.
      edition_v1: corps && corps.attachables.any? ? CHEMINS.edit_hub_settings_nova_skill_path(skill) : nil
    }
  end

  def depot(repo)
    { id: repo.id, url: repo.repo_url, actif: repo.enabled, jeton: repo.access_token.present? }
  end

  def duree(moment) = ActionController::Base.helpers.time_ago_in_words(moment)
end
