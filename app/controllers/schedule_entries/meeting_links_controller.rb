module ScheduleEntries
  # T9 Réunions (ISC-821, #997) — OBTENIR UN LIEN GOOGLE MEET, depuis la ligne
  # Lieu de la fiche (D13).
  #
  # Ressource SINGULIÈRE : une réunion n'a qu'une porte. La garde — organisateurs
  # seulement, jamais un second lien par accident — vit AU MODÈLE
  # (`ScheduleEntry#create_meeting_link!`) ; ce contrôleur la TRADUIT, comme le
  # font les transitions de statut.
  #
  # Les trois refus mènent à trois flashes distincts, parce qu'ils appellent
  # trois réponses différentes : qui (pas organisateur), quoi (un lien est déjà
  # là), et « Google n'est pas encore branché » — qui n'est PAS une panne mais
  # un état de première classe (même patron que la chaîne de transcription, T7).
  class MeetingLinksController < ApplicationController
    before_action :require_hub
    before_action :set_entry

    rescue_from ScheduleEntry::NotOrganizerError, with: :pas_organisateur
    rescue_from ScheduleEntry::MeetingLinkError, with: :deja_un_lien
    rescue_from GoogleMeet::NotConfigured, with: :pas_configure
    rescue_from GoogleMeet::ApiError, with: :google_refuse

    def create
      @entry.create_meeting_link!(Current.user)
      renvoyer(notice: t("meeting_link.flash_cree"))
    end

    private

    def set_entry
      @recording = visible_recording!("ScheduleEntry", params[:schedule_entry_id])
      @entry = @recording.recordable
    end

    def renvoyer(notice: nil, alert: nil)
      redirect_to schedule_entry_path(@recording), notice: notice, alert: alert
    end

    def pas_organisateur = renvoyer(alert: t("meeting_link.erreur_organisateur"))
    def deja_un_lien = renvoyer(alert: t("meeting_link.erreur_deja"))

    # La liste nominative de ce qui manque part dans le LOG, pas à l'écran :
    # elle sert au diagnostic, et une personne en réunion n'a rien à faire d'un
    # chemin de fichier. `GoogleMeet::Config.missing` la donne en une commande.
    def pas_configure(erreur)
      Rails.logger.warn("[GoogleMeet] non configuré : #{erreur.missing.join(' · ')}")
      renvoyer(alert: t("meeting_link.erreur_non_configure"))
    end

    # Google a répondu, mais mal. Son message est LISIBLE et il dit QUOI REFAIRE
    # (« le jeton de rafraîchissement n'est plus valable », « le jeton n'a pas le
    # droit de créer des espaces Meet ») — et il ne peut pas porter un secret :
    # le caviardage est posé à la racine de `GoogleMeet::Error`.
    def google_refuse(erreur)
      Rails.logger.warn("[GoogleMeet] refus de Google : #{erreur.message}")
      renvoyer(alert: t("meeting_link.erreur_google", detail: erreur.message))
    end
  end
end
