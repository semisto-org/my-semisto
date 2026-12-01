# Phase 6b.2 — un « pack d'inscription » : lot de tarifs (ParticipantCategory) d'UNE
# activité vendu ensemble à prix groupé, que le participant sélectionne à son
# inscription. Fidèle au legacy `academy/training_pack` (rattaché à une formation,
# groupe des catégories, prix sur le pack). RECORDABLE (comme ParticipantCategory) :
# vit sur le bucket de l'activité, composé sous la ParticipantList — pas d'architecture
# parallèle, il hérite spine/commentaires/API par construction. Le prix VIT SUR LE
# PACK (`price_cents`, cohérent avec ParticipantCategory). Réversible.
class CreateTrainingPacks < ActiveRecord::Migration[8.1]
  def change
    create_table :training_packs do |t|
      t.string :name, null: false
      t.integer :price_cents, null: false, default: 0
      t.timestamps
    end
  end
end
