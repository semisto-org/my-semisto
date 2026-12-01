# Rattache dépenses, recettes et comptes de trésorerie à leur structure —
# backfill : tout l'existant va à la structure PAR DÉFAUT du hub (Semisto ASBL).
class AddStructureToFinancials < ActiveRecord::Migration[8.1]
  def change
    %i[expenses revenues cash_accounts].each do |table|
      add_reference table, :structure, null: true, foreign_key: true
      reversible do |dir|
        dir.up do
          execute <<~SQL
            UPDATE #{table} SET structure_id = structures.id
            FROM structures
            WHERE structures.hub_id = #{table}.hub_id AND structures."default" = TRUE
          SQL
        end
      end
      change_column_null table, :structure_id, false
    end
  end
end
