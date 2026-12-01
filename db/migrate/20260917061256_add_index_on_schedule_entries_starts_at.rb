# ISC-1274 (#1256) — `schedule_entries` n'avait AUCUN index sur `starts_at`.
#
# C'était sans conséquence tant que les seules lectures datées étaient celles du
# calendrier et de « Mes événements » — deux écrans qu'on ouvre exprès. Le bouton
# flottant vers l'événement en cours change l'échelle : sa fenêtre du jour est
# mesurée au rendu du layout, donc sur CHAQUE page de CHAQUE utilisateur
# connecté. Un balayage complet de la table à ce rythme est une dépense
# permanente pour un bouton qui, la plupart du temps, ne s'affiche pas.
class AddIndexOnScheduleEntriesStartsAt < ActiveRecord::Migration[8.1]
  def change
    add_index :schedule_entries, :starts_at
  end
end
