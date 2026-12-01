# #749 — les KILOMÈTRES se saisissent sur le timesheet lui-même. Décision Michael
# du 2026-08-19 : la note de frais manuelle disparaît, « timesheet seulement ».
#
# `mileage_claim_id` est le lien qui garantit qu'un kilomètre n'est JAMAIS
# remboursé deux fois : le job mensuel ne ramasse que les lignes NON liées, et
# les lie dans la même transaction que la note qu'il crée.
class AddKilometersToTimesheets < ActiveRecord::Migration[8.1]
  def change
    add_column :timesheets, :kilometers, :integer, default: 0, null: false
    add_reference :timesheets, :mileage_claim, foreign_key: true, null: true, index: true
  end
end
