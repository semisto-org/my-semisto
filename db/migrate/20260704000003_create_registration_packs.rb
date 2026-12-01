# Phase 6b.2 — sélection d'un pack PAR un participant à son inscription. Fidèle au
# legacy `academy/registration_pack` (registration ↔ pack + quantity + prix figé).
# Many-to-many participant ↔ pack : un participant peut prendre PLUSIEURS packs. Trace
# la RECETTE (débloque le reporting financier Academio). Exclue de l'API (donnée de
# recettes — surface API avec Administratio, Phase 8, comme Payment).
#
# `price_cents` = prix unitaire FIGÉ à la sélection (snapshot) ; le sous-total =
# price_cents × quantity. Les recettes historiques restent stables si le prix du pack
# change ensuite. `on_delete: :cascade` côté participant (sa sélection disparaît avec
# lui) ; côté pack, PAS de cascade — on protège l'historique de recettes (un pack déjà
# vendu ne se supprime pas, cf. `restrict_with_error` au modèle). Réversible.
class CreateRegistrationPacks < ActiveRecord::Migration[8.1]
  def change
    create_table :registration_packs do |t|
      t.references :participant, null: false, foreign_key: { on_delete: :cascade }
      t.references :training_pack, null: false, foreign_key: true
      t.integer :quantity, null: false, default: 1
      t.integer :price_cents, null: false, default: 0
      t.timestamps
    end
    add_index :registration_packs, [ :participant_id, :training_pack_id ], unique: true, name: "index_registration_packs_on_participant_and_pack"
  end
end
