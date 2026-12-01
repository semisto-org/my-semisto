# 2026-11-03 — LES MISSIONS DES FOOD FOREST HEROES (Michael, Welcome Day du
# 8 novembre). Une mission du hub, ponctuelle ou au long cours (un « rôle »),
# avec ses photos légendées, ses résultats attendus, ses indicateurs
# facultatifs, et les membres qui disent « Ça m'intéresse ».
class CreateMissions < ActiveRecord::Migration[8.1]
  def change
    create_table :missions do |t|
      t.references :hub, null: false, foreign_key: true
      t.string :title, null: false
      t.string :status, null: false, default: "open"
      t.string :duration_kind, null: false, default: "one_off"
      t.date :starts_on
      t.date :ends_on
      t.integer :places, null: false, default: 1
      t.decimal :hours_envelope, precision: 7, scale: 2
      t.string :category
      t.string :location_kind, null: false, default: "on_site"
      t.string :location
      t.boolean :first_step, null: false, default: false
      t.references :referent, foreign_key: { to_table: :members }
      t.references :created_by, foreign_key: { to_table: :members }
      t.datetime :published_at
      t.datetime :completed_at
      t.timestamps
    end
    add_index :missions, %i[hub_id status]

    create_table :mission_photos do |t|
      t.references :mission, null: false, foreign_key: { on_delete: :cascade }
      t.string :caption
      t.integer :position, null: false, default: 0
      t.timestamps
    end

    create_table :mission_outcomes do |t|
      t.references :mission, null: false, foreign_key: { on_delete: :cascade }
      t.string :title, null: false
      t.integer :position, null: false, default: 0
      t.datetime :achieved_at
      t.timestamps
    end

    create_table :mission_indicators do |t|
      t.references :mission, null: false, foreign_key: { on_delete: :cascade }
      t.string :name, null: false
      t.string :unit
      t.decimal :target, precision: 12, scale: 2
      t.decimal :value, precision: 12, scale: 2, null: false, default: 0
      t.integer :position, null: false, default: 0
      t.timestamps
    end

    create_table :mission_interests do |t|
      t.references :mission, null: false, foreign_key: { on_delete: :cascade }
      t.references :member, null: false, foreign_key: true
      t.text :note
      t.timestamps
    end
    add_index :mission_interests, %i[mission_id member_id], unique: true
  end
end
