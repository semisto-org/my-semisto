# Audit comptable (priorité 7) — l'IMPORT CODA : chaque fichier importé laisse une
# trace (qui, quand, quel compte, quels soldes, combien de mouvements créés,
# reconnus ou déjà là) et ses mouvements portent leur empreinte bancaire, qui
# empêche un même mouvement d'entrer deux fois quand les exports se chevauchent.
class CreateCodaImports < ActiveRecord::Migration[8.1]
  def change
    create_table :coda_imports do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :cash_account, null: false, foreign_key: true
      t.references :imported_by, foreign_key: { to_table: :users }
      t.string :filename, null: false, default: ""
      t.string :account_iban, null: false, default: ""
      t.date :old_balance_on
      t.bigint :old_balance_cents
      t.date :new_balance_on
      t.bigint :new_balance_cents
      t.integer :created_count, null: false, default: 0
      t.integer :adopted_count, null: false, default: 0
      t.integer :skipped_count, null: false, default: 0
      t.integer :ignored_count, null: false, default: 0
      t.jsonb :adopted_transaction_ids, null: false, default: []
      t.datetime :undone_at
      t.timestamps
    end

    add_column :transactions, :bank_ref, :string
    add_reference :transactions, :coda_import, foreign_key: { on_delete: :nullify }
    add_index :transactions, %i[cash_account_id bank_ref], unique: true, where: "bank_ref IS NOT NULL"
  end
end
