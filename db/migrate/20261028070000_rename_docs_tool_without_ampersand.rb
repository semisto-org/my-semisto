# Michael (2026-10-28) — pas de « & » dans les libellés de menus ni les titres :
# l'outil « Docs & Fichiers » devient « Docs et fichiers ». Le nouveau défaut vit
# dans `ui.tool_vault` ; ici, les outils déjà installés qui portent encore l'ancien
# titre par défaut, à l'égalité STRICTE — un titre personnalisé n'est jamais touché.
#
# En SQL, sans modèle, comme les autres migrations de données.
class RenameDocsToolWithoutAmpersand < ActiveRecord::Migration[8.1]
  OLD_TITLES = [ "Docs & Fichiers", "Docs & fichiers" ].freeze
  NEW_TITLE = "Docs et fichiers".freeze

  def up
    olds = OLD_TITLES.map { |t| connection.quote(t) }.join(", ")
    new_title = connection.quote(NEW_TITLE)
    execute "UPDATE recordings SET title = #{new_title} WHERE recordable_type = 'Vault' AND title IN (#{olds})"
    execute "UPDATE tools SET name = #{new_title} WHERE kind = 'vault' AND name IN (#{olds})"
  end

  def down
    old_title = connection.quote(OLD_TITLES.first)
    new_title = connection.quote(NEW_TITLE)
    execute "UPDATE recordings SET title = #{old_title} WHERE recordable_type = 'Vault' AND title = #{new_title}"
    execute "UPDATE tools SET name = #{old_title} WHERE kind = 'vault' AND name = #{new_title}"
  end
end
