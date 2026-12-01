module ScheduleEntries
  # T3 Réunions (ISC-828/D9) — l'avancement MANUEL du point courant, par
  # l'écran. Deux gestes : PATCH (« passer à ce point ») et POST finish
  # (« terminer ce point » — avance au suivant de l'ODJ, libère au bout).
  #
  # La réponse est un 204 : le modèle rediffuse la section ODJ ET le fragment
  # du bandeau chez TOUS les abonnés (AgendaItem.diffuser), l'acteur compris —
  # même mécanique que le drag (reorder). La garde — organisateurs seulement,
  # réunion en cours — vit AU MODÈLE (règle spine) ; ici on ne fait que la
  # traduire : 403 pour le POST forgé d'un non-organisateur, 409 pour la course
  # (la réunion s'est terminée entre-temps).
  class CurrentAgendaItemsController < ApplicationController
    before_action :require_hub
    before_action :set_entry

    rescue_from ScheduleEntry::NotOrganizerError, with: :organisateurs_seulement
    rescue_from ScheduleEntry::MeetingStateError, with: :etat_illegal
    rescue_from ScheduleEntry::NotAMeeting, with: :pas_une_reunion # ISC-1260 (#1255)

    def update
      item = @entry.agenda_items.find(params.require(:agenda_item_id))
      @entry.move_to_agenda_item!(item, Current.user)
      head :no_content
    end

    def finish
      @entry.finish_current_agenda_item!(Current.user)
      head :no_content
    end

    private

    def set_entry
      @recording = visible_recording!("ScheduleEntry", params[:schedule_entry_id])
      @entry = @recording.recordable
    end

    def organisateurs_seulement = head(:forbidden)
    def etat_illegal = head(:conflict)
    def pas_une_reunion = head(:unprocessable_content)
  end
end
