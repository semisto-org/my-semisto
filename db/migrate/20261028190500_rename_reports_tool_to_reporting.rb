# Michael (2026-10-28) — l'outil « Rapports » d'un projet s'appelle « Reporting ».
# Le nouveau défaut vit dans `ui.tool_reporting` ; ici, les outils déjà
# installés qui portent encore l'ancien nom par défaut, à l'égalité STRICTE :
# un nom personnalisé n'est jamais touché. Un hub qui avait posé « Rapports »
# comme nom maison retombe sur le défaut. L'outil n'a pas de racine (vue
# agrégée), il n'y a donc pas de titre de recording à suivre.
#
# En SQL, sans modèle, comme les autres migrations de données.
class RenameReportsToolToReporting < ActiveRecord::Migration[8.1]
  OLD_NAME = "Rapports".freeze
  NEW_NAME = "Reporting".freeze

  def up
    old_name = connection.quote(OLD_NAME)
    new_name = connection.quote(NEW_NAME)
    execute "UPDATE tools SET name = #{new_name} WHERE kind = 'reporting' AND name = #{old_name}"
    execute "UPDATE hubs SET custom_tool_names = custom_tool_names - 'reporting' WHERE custom_tool_names->>'reporting' = #{old_name}"
  end

  def down
    old_name = connection.quote(OLD_NAME)
    new_name = connection.quote(NEW_NAME)
    execute "UPDATE tools SET name = #{old_name} WHERE kind = 'reporting' AND name = #{new_name}"
  end
end
