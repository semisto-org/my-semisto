# « To-do List Templates » — leur bibliothèque de modèles de liste, relevée le
# 2026-08-02 : « Save yourself time by creating to-do templates you can drop into
# any project. Everyone on your account can edit and create their own lists from
# these templates. »
#
# Le modèle vit au HUB, pas dans un projet : c'est tout l'intérêt — on le dépose
# dans n'importe quel projet. Les tâches du modèle sont ordonnées ; leur ordre est
# celui qu'elles auront dans la liste créée.
class CreateTodolistTemplates < ActiveRecord::Migration[8.1]
  def change
    create_table :todolist_templates do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :creator, null: false, foreign_key: { to_table: :users }
      t.string :name, null: false
      t.text :description
      t.timestamps
      t.index %i[hub_id name]
    end

    create_table :todolist_template_items do |t|
      t.references :todolist_template, null: false, foreign_key: true
      t.string :title, null: false
      t.text :notes
      t.integer :position, null: false, default: 0
      t.timestamps
      t.index %i[todolist_template_id position]
    end
  end
end
