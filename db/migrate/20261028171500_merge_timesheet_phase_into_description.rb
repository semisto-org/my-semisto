# 2026-10-28 (Michael) — « Mes heures » n'a plus qu'UN champ, « Notes ou phase ».
# Les phases déjà saisies rejoignent la note : « Phase · note », ou la phase seule
# si la note est vide ; une note qui contient déjà la phase ne bouge pas.
#
# La colonne `phase` reste en place : le rapport financier d'un projet de design
# (`Financio::ProjectReport`) regroupe encore ses heures par phase.
class MergeTimesheetPhaseIntoDescription < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL
      UPDATE timesheets
         SET description = CASE
               WHEN description IS NULL OR btrim(description) = '' THEN btrim(phase)
               WHEN strpos(lower(description), lower(btrim(phase))) > 0 THEN description
               ELSE btrim(phase) || ' · ' || description
             END
       WHERE phase IS NOT NULL AND btrim(phase) <> ''
    SQL
  end

  # Rien à défaire : la phase n'a pas quitté sa colonne.
  def down; end
end
