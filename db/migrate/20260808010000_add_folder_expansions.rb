class AddFolderExpansions < ActiveRecord::Migration[8.1]
  # #569 — parcourir les dossiers du coffre sans changer de page, l'état AU
  # SERVEUR (repris de la PR #505, dont la branche avait semé ces deux
  # structures dans la DB dev partagée sans que la migration soit jamais
  # mergée — le fantôme du schema que #661 a inventorié).
  #
  # Deux états, personnels tous les deux, et volontairement de natures
  # différentes :
  #
  # · `folder_expansions` — quels dossiers CE lecteur a ouverts. Calque exact de
  #   `column_collapses` (ISC-131.4) : une ligne = un état, sa présence porte le
  #   sens. Sémantique inversée, parce que le défaut l'est aussi — une colonne
  #   est ouverte par défaut, un dossier fermé.
  #
  # · `users.keep_folders_open` — l'interrupteur, une préférence de lecture qui
  #   n'a aucune raison de changer d'un coffre à l'autre. Il rejoint donc les
  #   autres préférences personnelles déjà portées par `users`, plutôt que
  #   d'inventer une troisième table pour un booléen.
  def change
    add_column :users, :keep_folders_open, :boolean, default: false, null: false

    create_table :folder_expansions do |t|
      t.references :user, null: false, foreign_key: true
      t.references :recording, null: false, foreign_key: true
      t.timestamps
    end
    add_index :folder_expansions, [ :user_id, :recording_id ], unique: true
  end
end
