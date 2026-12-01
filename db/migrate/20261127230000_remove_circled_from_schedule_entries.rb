# « Mettre en évidence » supprimé des événements (Michael, 2026-11-27) : la
# case du composer, l'accent du calendrier et le paramètre d'API partent avec
# la colonne.
class RemoveCircledFromScheduleEntries < ActiveRecord::Migration[8.1]
  def change
    remove_column :schedule_entries, :circled, :boolean, default: false, null: false
  end
end
