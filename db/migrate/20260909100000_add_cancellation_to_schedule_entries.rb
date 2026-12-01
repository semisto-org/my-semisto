# ISC-1038 (#1161) — ANNULER un événement sans le supprimer.
#
# Trois colonnes et rien de plus : QUAND (l'horodatage porte aussi l'état — un
# `cancelled?` dérivé, jamais une colonne d'état à désynchroniser, même règle que
# `meeting_started_at`), QUI, et POURQUOI (facultatif). La corbeille reste ce
# qu'elle est ; annuler et supprimer ne disent pas la même chose.
class AddCancellationToScheduleEntries < ActiveRecord::Migration[8.1]
  def change
    add_column :schedule_entries, :cancelled_at, :datetime
    add_column :schedule_entries, :cancellation_reason, :string
    add_reference :schedule_entries, :cancelled_by, null: true, foreign_key: { to_table: :users }
    # Les listes filtrent sur « non annulé » à chaque rendu de calendrier : un
    # index partiel suffit, les annulés sont la minorité.
    add_index :schedule_entries, :cancelled_at, where: "cancelled_at IS NOT NULL"
  end
end
