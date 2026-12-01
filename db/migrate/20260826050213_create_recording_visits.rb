# #822 — le journal « j'étais là » des ÉLÉMENTS, pour que ⌘J propose ce que
# J'AI ouvert plutôt que ce qui a bougé dans le hub.
#
# `ProjectVisit` existait déjà mais ne trace que les projets. Même patron ici,
# volontairement : une ligne par paire personne/élément, seule la récence bouge.
#
# SURTOUT PAS une projection dans la spine : une visite n'est pas un fait de
# contenu, elle n'a ni auteur public, ni corbeille, ni abonnement, ni activité.
# La mettre dans `recordings` ferait grossir la spine d'un bruit que tout ce qui
# la lit devrait ensuite filtrer.
class CreateRecordingVisits < ActiveRecord::Migration[8.1]
  def change
    create_table :recording_visits do |t|
      t.references :user, null: false, foreign_key: true
      t.references :recording, null: false, foreign_key: true
      t.datetime :visited_at, null: false
      t.timestamps
    end

    # L'unicité fait l'upsert : une paire, une ligne, la récence écrasée.
    add_index :recording_visits, %i[user_id recording_id], unique: true
    # La lecture du jump : « mes N derniers », triés par récence.
    add_index :recording_visits, %i[user_id visited_at]
  end
end
