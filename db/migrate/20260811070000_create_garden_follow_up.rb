class CreateGardenFollowUp < ActiveRecord::Migration[8.1]
  def change
    # 7b.4-V1.x T9 (ISC-533/534, PRD §6.10) — le suivi de vie du jardin après
    # la plantation : ce qui a VRAIMENT été planté, ce qu'on y a fait, et ce
    # qu'on a observé en revenant. Trois recordables du projet design.

    # Le registre des plantes : la vérité du « planté », face au plan.
    create_table :plant_records do |t|
      t.string :status, null: false, default: "alive"
      t.integer :health_score, null: false, default: 100
      t.text :notes
      t.bigint :plant_marker_id # le marqueur du plan, quand il est connu
      t.bigint :palette_item_id # l'espèce retenue, quand elle l'est
      t.timestamps
      t.index :plant_marker_id
      t.index :palette_item_id
    end

    create_table :interventions do |t|
      t.date :happened_on, null: false
      t.string :kind, null: false
      t.text :notes
      t.bigint :plant_record_id # ciblée sur une plante, ou sur tout le jardin
      t.timestamps
      t.index :plant_record_id
    end

    create_table :follow_up_visits do |t|
      t.date :happened_on, null: false
      t.string :kind, null: false
      t.text :notes
      t.timestamps
    end

    # ISC-534 — la date de plantation RÉELLE : l'année 0 de la vue temporelle.
    # Sans elle, la simulation ne peut pas dire « où on devrait en être ».
    add_column :projects, :design_planted_on, :date
  end
end
