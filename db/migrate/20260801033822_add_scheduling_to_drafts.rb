class AddSchedulingToDrafts < ActiveRecord::Migration[8.1]
  # ISC-159 — programmer la publication d'un document.
  #
  # Le brouillon EST le document non publié : la programmation se pose donc sur
  # lui, pas dans une table parallèle. Un brouillon programmé reste un brouillon
  # — modifiable, annulable — jusqu'à son échéance. C'est ce qui rend « annuler
  # la programmation » gratuit : on efface une date, on ne défait rien.
  #
  # Le choix de notification est figé AU MOMENT de la programmation, pas à la
  # publication : c'est celui que l'auteur a fait en connaissance de cause, et
  # personne ne sera là pour le refaire à 9 h du matin.
  def change
    add_column :drafts, :publish_at, :datetime
    add_column :drafts, :notify_mode, :string
    add_column :drafts, :notify_user_ids, :jsonb, default: [], null: false
    add_index :drafts, :publish_at
  end
end
