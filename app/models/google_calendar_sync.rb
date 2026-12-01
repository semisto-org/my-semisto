# G1 Phase 14 (ISC-1085, #1172) — LA BASCULE, PAR HUB, ÉTEINTE PAR DÉFAUT.
#
# Cette tranche fait partir de VRAIS e-mails à de VRAIES personnes, dont des
# externes. Ce qui rend la chose acceptable n'est pas la qualité du code : c'est
# qu'on puisse l'éteindre, et qu'elle soit éteinte tant que personne ne l'a
# allumée explicitement pour SON hub. Éteinte, rien ne part et l'application se
# comporte exactement comme avant la tranche — aucune régression possible.
#
# Le réglage se range dans le jsonb `hubs.settings`, sur le motif déjà en place
# (`WelcomeScreen`, `ConceptioSettings`, `WalOnMapLayers`) : AUCUNE migration
# pour un booléen par hub.
#
# Par HUB et pas global : l'isolation multi-hubs vaut aussi pour ce qui sort de
# l'application. Allumer Wallonie ne doit pas faire partir les événements de
# Catalunya dans le même agenda Google.
class GoogleCalendarSync
  KEY = "google_calendar_sync".freeze

  # Les quatre états qu'une fiche d'événement peut afficher, et que l'API
  # sérialise tels quels (ISC-1088).
  STATES = %w[off pending synced failed].freeze

  class << self
    def enabled?(hub) = stored(hub)["enabled"] == true

    # Allumée ET configurée : ce qui fait vraiment partir quelque chose. Les
    # deux questions restent DISTINCTES partout, parce qu'elles n'appellent pas
    # le même geste — « éteinte » se règle d'un clic dans les réglages du hub,
    # « pas branchée » demande de refaire un jeton OAuth.
    def active?(hub) = enabled?(hub) && GoogleCalendar::Config.available?

    def stored(hub)
      raw = hub&.settings.is_a?(Hash) ? hub.settings[KEY] : nil
      raw.is_a?(Hash) ? raw : {}
    end

    # Écrit l'interrupteur. On `merge` plutôt qu'on remplace `settings` : le
    # jsonb est partagé avec les autres réglages du hub (écran d'accueil,
    # politique de devis, calques WalOnMap) — l'écraser les emporterait.
    def store!(hub, enabled)
      valeur = ActiveModel::Type::Boolean.new.cast(enabled) ? true : false
      hub.update!(settings: (hub.settings || {}).merge(KEY => { "enabled" => valeur }))
      valeur
    end

    # L'ÉTAT D'UN ÉVÉNEMENT, en un mot — lu par la fiche, par l'API et par les
    # tests. Une seule définition, pour que l'écran et le jeton ne disent jamais
    # deux choses différentes.
    #
    #   off     la bascule du hub est éteinte — ce hub ne fait pas de Google
    #   failed  la dernière tentative a été refusée, et on sait pourquoi
    #   synced  l'événement a son jumeau dans l'agenda Google
    #   pending la poussée est attendue mais pas encore faite
    #
    # `off` répond à la BASCULE, pas à la configuration : un hub qui a allumé
    # mais dont le jeton manque est bien en attente — rien n'est encore parti,
    # et ça partira dès que le jeton sera là. Dire « éteint » à cet endroit
    # ferait disparaître la ligne de la fiche exactement quand elle est utile.
    # Le manque de configuration, lui, se dit là où il se règle : l'écran des
    # réglages du hub.
    def state(entry)
      hub = entry&.recording&.bucket&.hub
      return "off" unless enabled?(hub)
      return "failed" if entry.google_sync_failed_at.present?
      return "synced" if entry.google_event_id.present?

      "pending"
    end

    # L'adresse de l'événement dans Google, pour le lien « Dans Google Agenda ».
    # Construite et non stockée : c'est une fonction de l'identifiant.
    def event_url(entry)
      identifiant = entry&.google_event_id
      return nil if identifiant.blank?

      "https://calendar.google.com/calendar/u/0/r/eventedit/#{ERB::Util.url_encode(identifiant)}"
    end
  end
end
