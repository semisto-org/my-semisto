module ScheduleEntries
  # T8 Réunions (ISC-815/832, #997) — « Rédige le compte rendu », et « Partage-le ».
  #
  # Ce contrôleur ne décide RIEN : les trois gardes (organisateur, réunion
  # terminée, compte rendu humain protégé) vivent au modèle
  # (`ScheduleEntry#request_minutes!`, règle spine — l'écran, l'API et la
  # console passent toutes par là). Il les TRADUIT, et il enfile le job.
  #
  # `force` n'est pas un contournement de garde mais son ACQUITTEMENT : il ne
  # peut venir que de la modale de confirmation, et il dit « oui, je sais qu'il
  # y a un compte rendu écrit à la main, remplace-le ».
  class MinutesController < ApplicationController
    before_action :require_hub
    before_action :set_entry

    rescue_from ScheduleEntry::NotOrganizerError, with: :organizers_only
    rescue_from ScheduleEntry::MeetingStateError, with: :wrong_state
    rescue_from ScheduleEntry::MinutesOverwriteError, with: :overwrite_refused
    rescue_from ScheduleEntry::NotAMeeting, with: :not_a_meeting # ISC-1260 (#1255)

    def create
      @entry.request_minutes!(Current.user, force: params[:force].present?)
      redirect_to schedule_entry_path(@recording), notice: t("flash.meeting_minutes.demande")
    end

    # ISC-1034 (#1113) — ÉCRIRE le compte rendu à la main. Le geste existait, mais
    # il passait par le formulaire d'édition de TOUT l'événement, où le compte
    # rendu est un champ parmi une douzaine ; ici, l'éditeur ne porte que lui.
    #
    # Ouvert à quiconque VOIT l'événement — exactement l'audience de
    # `schedule_entries#edit`, qui était le seul chemin jusqu'ici : le repli
    # déplace un geste, il ne change pas qui y a droit. La porte reste au modèle
    # (`write_minutes_by_hand!`), comme Nova passe par `request_minutes!`.
    def update
      @entry.write_minutes_by_hand!(Current.user, params.require(:schedule_entry)[:minutes])
      @recording.record_event!(actor: Current.user, action: "updated")
      redirect_to schedule_entry_path(@recording), notice: t("flash.meeting_minutes.ecrit")
    end

    # ISC-832 — re-prévenir les participants après une retouche. Le compte rendu
    # ne bouge pas ; seule la notification repart.
    def share
      raise ScheduleEntry::NotOrganizerError unless @entry.actionable_by?(Current.user) # ISC-1041 (#1161)
      raise ScheduleEntry::MeetingStateError, "aucun compte rendu à partager" unless @entry.minutes?

      @entry.notify_minutes!(actor: Current.user)
      redirect_to schedule_entry_path(@recording), notice: t("flash.meeting_minutes.partage")
    end

    private

    def set_entry
      @recording = visible_recording!("ScheduleEntry", params[:schedule_entry_id])
      @entry = @recording.recordable
    end

    def organizers_only = head(:forbidden)
    def wrong_state = head(:conflict)
    def overwrite_refused = head(:conflict)
    def not_a_meeting = head(:unprocessable_content)
  end
end
