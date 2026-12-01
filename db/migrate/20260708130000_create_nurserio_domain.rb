# P.1 — domaine Nurserio (pépinière) : référentiels hub-scopés (sites/contenants),
# lots de stock (FK Planto), commandes gardées + lignes. EXCLUS de l'API polymorphe
# (registre ISC-224), même patron que les finances (Administratio). Montants en cents.
class CreateNurserioDomain < ActiveRecord::Migration[8.1]
  def change
    create_table :nursery_sites do |t|
      t.references :hub, null: false, foreign_key: true
      t.string :name, null: false
      t.string :nursery_type, null: false, default: "semisto" # semisto / partner
      t.string :integration, null: false, default: "platform"  # platform / manual
      t.boolean :is_pickup_point, null: false, default: true
      t.string :address, null: false, default: ""
      t.string :city, null: false, default: ""
      t.string :postal_code, null: false, default: ""
      t.string :country, null: false, default: ""
      t.string :contact_email, null: false, default: ""
      t.string :contact_name, null: false, default: ""
      t.string :contact_phone, null: false, default: ""
      t.decimal :latitude, precision: 10, scale: 6
      t.decimal :longitude, precision: 10, scale: 6
      t.jsonb :specialties, null: false, default: []
      t.timestamps
    end

    create_table :nursery_containers do |t|
      t.references :hub, null: false, foreign_key: true
      t.string :name, null: false
      t.string :short_name, null: false, default: ""
      t.decimal :volume_liters, precision: 8, scale: 2
      t.text :description, null: false, default: ""
      t.integer :sort_order, null: false, default: 0
      t.timestamps
    end

    create_table :nursery_stock_batches do |t|
      t.references :site, null: false, foreign_key: { to_table: :nursery_sites }
      t.references :species, null: false, foreign_key: { to_table: :plant_species }
      t.references :variety, foreign_key: { to_table: :plant_varieties }
      t.references :container, foreign_key: { to_table: :nursery_containers }
      t.integer :quantity, null: false, default: 0
      t.integer :available_quantity, null: false, default: 0
      t.integer :reserved_quantity, null: false, default: 0
      t.string :growth_stage, null: false, default: "young"  # seed/seedling/young/established/mature
      t.string :status, null: false, default: "available"    # available/in_production/sold_out/archived
      t.date :expected_availability_on
      t.string :availability_label, null: false, default: ""
      t.integer :price_cents
      t.boolean :accepts_semos, null: false, default: false # porté mais inerte v1
      t.integer :price_semos
      t.string :origin, null: false, default: ""
      t.date :sowing_date
      t.text :notes, null: false, default: ""
      t.datetime :deleted_at # soft-delete
      t.timestamps
      t.index :status
      t.index :deleted_at
    end

    create_table :nursery_orders do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :member, foreign_key: true # nullable — import legacy anonyme
      t.string :customer_name, null: false, default: ""
      t.string :customer_email, null: false, default: ""
      t.string :customer_phone, null: false, default: ""
      t.boolean :is_member, null: false, default: false
      t.string :price_level, null: false, default: "standard" # solidaire/standard/soutien (Standard seul v1)
      t.string :status, null: false, default: "new" # new/processing/ready/picked_up/cancelled
      t.string :order_number, null: false           # PEP-{année}-{NNNN}
      t.references :pickup_site, foreign_key: { to_table: :nursery_sites }
      t.integer :subtotal_cents, null: false, default: 0
      t.integer :total_cents, null: false, default: 0
      t.integer :subtotal_semos, null: false, default: 0
      t.integer :total_semos, null: false, default: 0
      t.text :notes, null: false, default: ""
      t.datetime :prepared_at
      t.datetime :ready_at
      t.datetime :picked_up_at
      t.date :desired_pickup_on # date de retrait souhaitée (vue Préparation P.3)
      t.timestamps
      t.index [ :hub_id, :order_number ], unique: true
      t.index [ :hub_id, :status ]
    end

    create_table :nursery_order_lines do |t|
      t.references :order, null: false, foreign_key: { to_table: :nursery_orders }
      t.references :stock_batch, null: false, foreign_key: { to_table: :nursery_stock_batches }
      t.references :site, null: false, foreign_key: { to_table: :nursery_sites }
      t.string :site_name, null: false, default: ""
      t.string :species_name, null: false, default: ""
      t.string :variety_name, null: false, default: ""
      t.string :container_name, null: false, default: ""
      t.integer :quantity, null: false, default: 1
      t.integer :reserved_quantity, null: false, default: 0
      t.integer :unit_price_cents, null: false, default: 0
      t.integer :unit_price_semos, null: false, default: 0
      t.boolean :pay_in_semos, null: false, default: false # inerte v1
      t.integer :total_cents, null: false, default: 0
      t.integer :total_semos, null: false, default: 0
      t.timestamps
    end
  end
end
