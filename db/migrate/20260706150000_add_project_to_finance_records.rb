# Academio ↔ Administratio — bilan financier par activité : une dépense ou une recette
# peut être RATTACHÉE à une activité de formation (Project kind:academy), pour mesurer
# la rentabilité par activité et par type. FK nullable (la plupart des écritures ne sont
# pas rattachées à une activité).
class AddProjectToFinanceRecords < ActiveRecord::Migration[8.1]
  def change
    add_reference :expenses, :project, null: true, foreign_key: true
    add_reference :revenues, :project, null: true, foreign_key: true
  end
end
