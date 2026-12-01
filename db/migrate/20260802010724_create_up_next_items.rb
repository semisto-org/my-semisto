# « Up Next » — leur zone de priorités personnelles, relevée le 2026-08-02 sur
# « My tasks » : « Focus on your priorities. Click the arrow ↑ next to a task to
# move it here. Up Next items also appear in your My Tasks tray, at the bottom of
# your screen. »
#
# Ce n'est PAS un regroupement par échéance — notre écran en faisait un, et le
# commentaire du code l'appelait déjà « Up Next ». C'est une liste courte que la
# personne CHOISIT : ce qu'elle compte faire ensuite, indépendamment des dates.
#
# Table de liaison plutôt qu'un tableau d'identifiants sur `users` : l'ordre
# compte, la contrainte d'unicité aussi, et un enregistrement supprimé doit
# emporter sa ligne.
class CreateUpNextItems < ActiveRecord::Migration[8.1]
  def change
    create_table :up_next_items do |t|
      t.references :user, null: false, foreign_key: true
      t.references :recording, null: false, foreign_key: true
      t.integer :position, null: false, default: 0
      t.timestamps
      t.index %i[user_id recording_id], unique: true
      t.index %i[user_id position]
    end
  end
end
