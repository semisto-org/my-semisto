# Administratio (finances) — comptes de trésorerie du hub. La CAISSE est un compte
# de type `cash` (une seule par hub, index partiel) ; on autorise aussi des comptes
# `bank`. Repris de legacy `bank_connections` (sans les intégrations GoCardless/Stripe).
# Hub-scopé (référentiel, ISC-204). Le solde n'est PAS stocké : il se calcule comme la
# somme des mouvements (cohérent avec l'ancienne app).
class CreateCashAccounts < ActiveRecord::Migration[8.1]
  def change
    create_table :cash_accounts do |t|
      t.references :hub, null: false, foreign_key: true
      t.string  :name, null: false
      t.string  :kind, null: false, default: "cash" # cash (caisse) | bank
      t.string  :iban, null: false, default: ""
      t.integer :position, null: false, default: 0
      t.timestamps
    end
    # Une seule caisse (kind cash) par hub.
    add_index :cash_accounts, :hub_id, unique: true, where: "kind = 'cash'", name: "index_one_caisse_per_hub"
  end
end
