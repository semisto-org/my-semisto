# Michael (2026-10-28) — on parle partout de « tâches » : l'outil « To-dos »
# devient « Tâches ». Le nouveau défaut vit dans `ui.tool_todoset` ; ici, les
# outils déjà installés qui portent encore l'ancien titre par défaut, à l'égalité
# STRICTE — un titre personnalisé n'est jamais touché. Un hub qui avait posé
# « To-dos » comme nom maison retombe sur le défaut.
#
# En SQL, sans modèle, comme les autres migrations de données.
class RenameTodosToolToTaches < ActiveRecord::Migration[8.1]
  OLD_TITLES = [ "To-dos", "To-Dos", "To-do", "To-Do", "Todos", "To do" ].freeze
  NEW_TITLE = "Tâches".freeze

  def up
    olds = OLD_TITLES.map { |t| connection.quote(t) }.join(", ")
    new_title = connection.quote(NEW_TITLE)
    execute "UPDATE recordings SET title = #{new_title} WHERE recordable_type = 'Todoset' AND title IN (#{olds})"
    execute "UPDATE tools SET name = #{new_title} WHERE kind = 'todoset' AND name IN (#{olds})"
    execute "UPDATE hubs SET custom_tool_names = custom_tool_names - 'todoset' WHERE custom_tool_names->>'todoset' IN (#{olds})"
  end

  def down
    old_title = connection.quote(OLD_TITLES.first)
    new_title = connection.quote(NEW_TITLE)
    execute "UPDATE recordings SET title = #{old_title} WHERE recordable_type = 'Todoset' AND title = #{new_title}"
    execute "UPDATE tools SET name = #{old_title} WHERE kind = 'todoset' AND name = #{new_title}"
  end
end
