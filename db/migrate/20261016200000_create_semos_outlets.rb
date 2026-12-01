# Semos — phase 7 de l'epic #826 (D17, D19, D21, D26, D29) : les débouchés.
#
# Deux tables, hors spine comme le reste des Semos :
#   - `semos_outlets` : ce qu'un pôle vend en Semos (un godet, une journée de
#     module, une visite…), à un prix en centi-Semos, avec ses plafonds (D19) :
#     par membre et par an (propre au débouché, ou commun aux débouchés du pôle
#     qui le partagent — « 30 plants par an », godets et fruitiers confondus),
#     un stock (« 3 places Semos par session ») et une fenêtre de vente.
#   - `semos_redemptions` : les bons. Acheter, c'est une écriture `purchase`
#     membre → portefeuille du pôle (D21) ET un bon que le membre présente au
#     pôle, qui le marque remis. Annuler un bon non remis contre-passe l'achat.
#     Le titre et le prix sont recopiés : le bon survit à la retouche du débouché.
class CreateSemosOutlets < ActiveRecord::Migration[8.1]
  def change
    create_table :semos_outlets do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :pole, null: false, foreign_key: true
      t.string :title, null: false
      t.text :description
      t.integer :price_cents, null: false
      t.integer :member_yearly_cap
      t.boolean :pole_wide_cap, null: false, default: false
      t.integer :stock
      t.date :available_from
      t.date :available_until
      t.boolean :active, null: false, default: true
      t.integer :position, null: false, default: 0
      t.references :created_by, foreign_key: { to_table: :users }
      t.timestamps
    end
    add_check_constraint :semos_outlets, "price_cents > 0", name: "semos_outlets_price_positive"
    add_check_constraint :semos_outlets, "stock IS NULL OR stock >= 0", name: "semos_outlets_stock_not_negative"
    add_check_constraint :semos_outlets, "member_yearly_cap IS NULL OR member_yearly_cap > 0",
      name: "semos_outlets_cap_positive"

    create_table :semos_redemptions do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :outlet, null: false, foreign_key: { to_table: :semos_outlets }
      t.references :member, null: false, foreign_key: true
      t.references :account, null: false, foreign_key: { to_table: :semos_accounts }
      t.references :entry, foreign_key: { to_table: :semos_entries }, index: { unique: true }
      t.string :code, null: false
      t.string :title, null: false
      t.integer :quantity, null: false
      t.integer :unit_price_cents, null: false
      t.integer :amount_cents, null: false
      t.string :status, null: false, default: "pending"
      t.datetime :honored_at
      t.references :honored_by, foreign_key: { to_table: :users }
      t.datetime :cancelled_at
      t.references :cancelled_by, foreign_key: { to_table: :users }
      t.timestamps
    end
    add_index :semos_redemptions, :code, unique: true
    add_index :semos_redemptions, %i[member_id created_at]
    add_check_constraint :semos_redemptions, "quantity > 0", name: "semos_redemptions_quantity_positive"
    add_check_constraint :semos_redemptions, "status IN ('pending', 'honored', 'cancelled')",
      name: "semos_redemptions_status_known"
  end
end
