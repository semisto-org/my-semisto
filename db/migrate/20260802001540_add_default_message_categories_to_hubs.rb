# « Change message categories » — leur écran d'Adminland, relevé le 2026-08-02 :
# « These categories are the defaults used for new projects, but you can create
# custom categories from within each project later if desired. Changes you make
# below won't apply to existing projects or project templates. »
#
# Même forme que les noms d'outils (#555) : une valeur de HUB qui décide de ce
# qu'auront les PROCHAINS projets. Vide = les cinq catégories d'origine.
class AddDefaultMessageCategoriesToHubs < ActiveRecord::Migration[8.1]
  def change
    add_column :hubs, :default_message_categories, :jsonb, null: false, default: []
  end
end
