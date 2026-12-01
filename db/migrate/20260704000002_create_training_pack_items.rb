# Phase 6b.2 — composition d'un pack : quels tarifs (ParticipantCategory) le pack
# regroupe, et en quelle quantité. Fidèle au legacy `academy/training_pack_item`
# (pack ↔ participant_category + quantity). Jointure pure (exclue de l'API, exposée
# via son pack). Unicité (pack, catégorie) : pas de doublon. `on_delete: :cascade`
# des deux côtés — retirer une catégorie ou supprimer le pack retire le lien.
# Réversible.
class CreateTrainingPackItems < ActiveRecord::Migration[8.1]
  def change
    create_table :training_pack_items do |t|
      t.references :training_pack, null: false, foreign_key: { on_delete: :cascade }
      t.references :participant_category, null: false, foreign_key: { on_delete: :cascade }
      t.integer :quantity, null: false, default: 1
      t.timestamps
    end
    add_index :training_pack_items, [ :training_pack_id, :participant_category_id ], unique: true, name: "index_pack_items_on_pack_and_category"
  end
end
