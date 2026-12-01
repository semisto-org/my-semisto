# Retour terrain du 2026-10-05 : tout le hub doit voir, dans le calendrier global,
# les séances des activités Academy — et pouvoir filer vers la page publique de
# l'activité sur le site. Le lien vit sur l'ACTIVITÉ (le type), pas sur chaque
# session : une page par activité du catalogue (décision Michael).
class AddWebsiteUrlToTrainingTypes < ActiveRecord::Migration[8.1]
  def change
    add_column :training_types, :website_url, :string, default: "", null: false
  end
end
