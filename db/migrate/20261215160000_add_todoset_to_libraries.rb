# frozen_string_literal: true

# « Tâches » du collectif : comme la Bibliothèque, un todoset qui ne vit dans
# aucun projet. Il est posé dans le seau `Library` du hub, à côté de la racine
# des dossiers, et ouvert à tous les membres actifs.
class AddTodosetToLibraries < ActiveRecord::Migration[8.1]
  def change
    add_reference :libraries, :todoset_recording, foreign_key: { to_table: :recordings, on_delete: :nullify }, null: true, index: true
  end
end
