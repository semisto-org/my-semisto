module ScheduleEntries
  # G1 Phase 14 (ISC-1085, #1172) — « RENVOYER VERS GOOGLE AGENDA », depuis le
  # menu ··· de la fiche.
  #
  # Ressource SINGULIÈRE : un événement a un jumeau Google, pas une collection.
  # Le geste est SYNCHRONE et pas enfilé — à la différence du miroir automatique,
  # qui passe par `GoogleCalendarSyncJob`. La raison est dans le flash : on
  # renvoie précisément parce que quelque chose a échoué, et un « c'est parti en
  # file d'attente » ne dirait rien de plus que ce qu'on savait déjà. Ici, la
  # réponse dit si ça a marché, et sinon ce qu'il faut refaire.
  #
  # La garde — organisateurs seulement — lit le MÊME prédicat que tous les
  # gestes de réunion (`ScheduleEntry#actionable_by?`, qui passe par
  # `organized_by?` et son repli du #1010).
  class GoogleSyncsController < ApplicationController
    before_action :require_hub
    before_action :set_entry

    rescue_from GoogleCalendar::Disabled, with: :desactivee
    rescue_from GoogleCalendar::NotConfigured, with: :pas_configure
    rescue_from GoogleCalendar::ApiError, with: :google_refuse

    def create
      return renvoyer(alert: t("google_calendar.erreur_organisateur")) unless @entry.actionable_by?(Current.user)

      GoogleCalendar.pousser!(@entry)
      renvoyer(notice: t("google_calendar.flash_pousse"))
    end

    private

    def set_entry
      @recording = visible_recording!("ScheduleEntry", params[:schedule_entry_id])
      @entry = @recording.recordable
    end

    def renvoyer(notice: nil, alert: nil)
      redirect_to schedule_entry_path(@recording), notice: notice, alert: alert
    end

    def desactivee = renvoyer(alert: t("google_calendar.erreur_desactivee"))

    # La liste nominative de ce qui manque part dans le LOG, pas à l'écran :
    # elle sert au diagnostic, et une personne devant sa fiche n'a rien à faire
    # d'un nom de variable d'environnement.
    def pas_configure(erreur)
      Rails.logger.warn("[GoogleCalendar] non configuré : #{erreur.missing.join(' · ')}")
      renvoyer(alert: t("google_calendar.erreur_non_configure"))
    end

    # Google a répondu, mais mal. Son message est LISIBLE et dit QUOI REFAIRE —
    # et il ne peut pas porter un secret : le caviardage est posé à la racine de
    # `GoogleCalendar::Error`.
    def google_refuse(erreur)
      Rails.logger.warn("[GoogleCalendar] refus de Google : #{erreur.message}")
      renvoyer(alert: t("google_calendar.erreur_google", detail: erreur.message))
    end
  end
end
