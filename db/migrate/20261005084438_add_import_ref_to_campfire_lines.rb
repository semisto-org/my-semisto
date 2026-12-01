# #1426 — l'import de l'historique Slack. Chaque ligne importée porte la clé de
# son message d'origine (« slack:<canal>:<ts> ») : rejouer l'import ne crée
# jamais de doublon, et une ligne écrite à la main n'en a pas.
class AddImportRefToCampfireLines < ActiveRecord::Migration[8.1]
  def change
    add_column :campfire_lines, :import_ref, :string
    add_index :campfire_lines, :import_ref, unique: true, where: "import_ref IS NOT NULL"
  end
end
