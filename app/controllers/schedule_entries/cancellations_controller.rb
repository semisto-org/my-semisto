module ScheduleEntries
  # ISC-1039 (#1161) — ANNULER / RÉTABLIR un événement, depuis l'écran.
  #
  # Ressource SINGULIÈRE, et c'est le dessin : un événement a un état
  # d'annulation, pas une collection d'annulations. `create` l'annule, `destroy`
  # le rétablit — les deux verbes que la corbeille emploie déjà pour dire la
  # même paire de gestes.
  #
  # Le contrôleur ne décide RIEN : la légalité (parent de série, réunion en
  # cours ou terminée, double annulation), la trace d'activité et les
  # notifications vivent au modèle (`ScheduleEntry#cancel!` / `#reinstate!`),
  # parce que l'API et la console y passent aussi. Ici on traduit le geste en
  # redirection et le refus en phrase — exactement ce que fait
  # `ScheduleEntriesController` pour les transitions de réunion.
  #
  # DROITS : ceux de Modifier / Supprimer (décision Michael, 2026-09-08) —
  # quiconque voit l'événement dans le projet. `visible_recording!` les porte,
  # et l'isolation inter-hubs avec (ISC-4).
  class CancellationsController < ApplicationController
    before_action :require_hub
    before_action :set_entry

    rescue_from ScheduleEntry::MeetingStateError do |e|
      redirect_to schedule_entry_path(@recording),
                  alert: t("flash.schedule_entries.cancel_refused", reason: e.message)
    end

    def create
      @entry.cancel!(Current.user, reason: params[:reason])
      redirect_to schedule_entry_path(@recording), notice: t("flash.schedule_entries.cancelled")
    end

    def destroy
      @entry.reinstate!(Current.user)
      redirect_to schedule_entry_path(@recording), notice: t("flash.schedule_entries.reinstated")
    end

    private

    def set_entry
      @recording = visible_recording!("ScheduleEntry", params[:schedule_entry_id])
      @entry = @recording.recordable
    end
  end
end
