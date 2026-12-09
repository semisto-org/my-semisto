module ScheduleEntries
  # T10 Réunions (ISC-830, #997) — LE MODE PROJECTION.
  #
  # Le mur des réunions physiques : la même réunion, rendue pour être lue de
  # l'autre bout de la salle. Point courant en très grand, temps écoulé, la
  # suite de l'ordre du jour, les actions posées — et rien d'autre. Pas de
  # barre, pas de sidebar, pas de fil : un écran projeté qui porte des
  # affordances est un écran que personne ne peut cliquer.
  #
  # Le mur vit dans l'app React (`/app/meetings/:id/projection`, relu toutes les
  # 5 secondes) : cette adresse v1 y redirige, après la même garde.
  #
  # LECTURE PURE. Aucun geste ici, donc aucune garde d'écriture : la frontière
  # est celle de la page (`visible_recording!`), la même pour tout le monde.
  # L'écran se met à jour seul par le flux `[entry, :projection]` — personne ne
  # va toucher l'ordinateur de la salle pendant la réunion.
  class ProjectionsController < ApplicationController
    before_action :require_hub

    def show
      @recording = visible_recording!("ScheduleEntry", params[:schedule_entry_id])
      @entry = @recording.recordable
      # ISC-1257 (#1255) — hors MODE RÉUNION, LE MUR N'EXISTE PAS : 404, jamais
      # un mur vide. Une projection sans ordre du jour ni point courant serait un
      # écran noir de cinq mètres qui ne dit rien — et le lien qui y mène n'est
      # de toute façon plus rendu.
      raise ActiveRecord::RecordNotFound unless @entry.meeting_mode?

      redirect_to "/app/meetings/#{@recording.id}/projection"
    end
  end
end
