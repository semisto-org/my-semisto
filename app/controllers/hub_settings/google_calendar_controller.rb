module HubSettings
  # G1 Phase 14 (ISC-1085, #1172) — L'INTERRUPTEUR « Synchroniser les événements
  # avec Google Agenda », pour CE hub, éteint par défaut.
  #
  # L'écran dit trois choses et pas une de plus : l'état de l'interrupteur, le
  # COMPTE Google qui portera les événements (`google@semisto.org` — qui allume
  # doit savoir de quel agenda on parle), et l'état de la configuration. Un
  # interrupteur allumé sur une configuration absente ne fait rien partir : les
  # deux questions restent distinctes, parce qu'elles appellent deux gestes
  # différents (allumer, ou refaire le jeton).
  class GoogleCalendarController < BaseController
    def index
      return redirige_vers_react
      @enabled = GoogleCalendarSync.enabled?(current_hub)
      @configured = GoogleCalendar::Config.available?
      @missing = GoogleCalendar::Config.missing
      @account = GoogleCalendar::Config.account
    end

    def update
      valeur = GoogleCalendarSync.store!(current_hub, params.dig(:hub, :google_calendar_sync))
      redirect_to hub_settings_google_calendar_path,
                  notice: t(valeur ? "google_calendar.reglage_active" : "google_calendar.reglage_desactive")
    end
  end
end
