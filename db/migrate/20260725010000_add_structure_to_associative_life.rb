# Structures juridiques — PHASE 2 (#405). Suite de `AddStructureToFinancials` :
# la vie associative se rattache elle aussi à une structure (décision Michael du
# 2026-07-23 : « chacune a son/ses comptes bancaires, sa caisse, son AG, ses
# membres… »). Même patron qu'en phase 1 : référence nullable → backfill vers la
# structure PAR DÉFAUT du hub → NOT NULL.
class AddStructureToAssociativeLife < ActiveRecord::Migration[8.1]
  TABLES = %i[general_assemblies member_enrollments membership_fee_rates membership_fees mileage_claims].freeze

  def change
    TABLES.each do |table|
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

    # La caisse n'est plus unique par hub mais par STRUCTURE : chaque structure tient
    # sa propre caisse. L'index unique partiel `index_one_caisse_per_hub` (une seule
    # caisse par hub, posé par `CreateCashAccounts`) devient donc composite.
    # (L'unicité applicative vit dans `CashAccount`, cet index en est le garde-fou.)
    reversible do |dir|
      dir.up do
        remove_index :cash_accounts, name: "index_one_caisse_per_hub"
        execute <<~SQL
          CREATE UNIQUE INDEX index_one_caisse_per_hub_structure
          ON cash_accounts (hub_id, structure_id) WHERE kind = 'cash'
        SQL
      end
      dir.down do
        execute "DROP INDEX IF EXISTS index_one_caisse_per_hub_structure"
        add_index :cash_accounts, :hub_id, unique: true, where: "kind = 'cash'", name: "index_one_caisse_per_hub"
      end
    end
  end
end
