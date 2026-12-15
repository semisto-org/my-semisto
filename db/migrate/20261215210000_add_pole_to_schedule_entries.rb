# Calendrier unique (Michael, 2026-12-15) : tous les événements vivent dans
# l'Agenda du hub (le QG). La couleur et le filtre « Pôles » de l'agenda venaient
# du projet de l'événement ; ils viennent désormais du pôle posé sur l'événement
# lui-même (nul = Transversal). Un pôle supprimé laisse l'événement transversal.
class AddPoleToScheduleEntries < ActiveRecord::Migration[8.1]
  def change
    add_reference :schedule_entries, :pole, null: true, foreign_key: { on_delete: :nullify }
  end
end
