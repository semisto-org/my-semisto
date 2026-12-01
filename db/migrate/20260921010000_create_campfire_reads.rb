# #1262 (ISC-1320) — LE MARQUEUR « LU » D'UN SALON, PAR PERSONNE.
#
# Table DÉDIÉE, et non `recording_visits` : la visite est une trace de confort
# pour le menu de saut (purgée à 60 lignes par personne, écrite en `rescue`
# silencieux). Un marqueur qui décide de ce qu'on voit en non-lu ne peut pas
# être purgé dans le dos de celui qui lit — perdre la ligne, ici, fait
# réapparaître des mois de conversation en « nouveau ».
class CreateCampfireReads < ActiveRecord::Migration[8.1]
  def change
    create_table :campfire_reads do |t|
      # `index: false` : l'index composite ci-dessous a `user_id` en tête, il
      # sert donc déjà toute recherche par personne. Le doubler coûterait une
      # écriture de plus à chaque pose de marqueur, pour rien.
      t.references :user, null: false, foreign_key: true, index: false
      t.references :campfire, null: false, foreign_key: true
      t.datetime :read_at, null: false
      t.timestamps
    end

    # Le couple est UNIQUE : c'est ce qui rend l'upsert possible (`unique_by`),
    # et c'est l'index que lit le décompte par salon.
    add_index :campfire_reads, %i[user_id campfire_id], unique: true
  end
end
