class CreateConceptioQuotes < ActiveRecord::Migration[8.1]
  def change
    # 7b.4-V1.x T3 (ISC-520→522, D7) — le module devis de Conceptio : parité
    # legacy `design_quotes` / `design_quote_lines`. Recordables du projet
    # design ; la facturation et l'encaissement restent Administratio.
    create_table :quotes do |t|
      t.string :title, null: false
      t.integer :version, null: false, default: 1
      t.string :status, null: false, default: "draft"
      t.string :vat_rate, null: false, default: "21"
      t.date :sent_on
      t.date :accepted_on
      t.date :valid_until
      t.text :client_comment
      # Montants REPRIS du legacy pour les devis dont les lignes n'ont pas
      # survécu (24 devis / 7 lignes dans le snapshot réel) : sans eux, un devis
      # importé afficherait 0 € — un mensonge. Ils ne servent QUE de repli.
      t.integer :legacy_subtotal_cents
      t.integer :legacy_total_cents
      # ISC-522 — le devis accepté qui a déjà donné sa pièce dans Administratio.
      t.bigint :revenue_id
      t.timestamps
      t.index :revenue_id
    end

    create_table :quote_lines do |t|
      t.string :description, null: false
      t.decimal :quantity, precision: 10, scale: 2, null: false, default: 1
      t.string :unit
      t.integer :unit_price_cents, null: false, default: 0
      t.integer :position, null: false, default: 0
      t.timestamps
    end
  end
end
