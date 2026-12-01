class AddMessageCategoryToDrafts < ActiveRecord::Migration[8.1]
  # #788 — un brouillon de message retient sa CATÉGORIE, comme il retient déjà son
  # tableau (#787). Sans elle, choisir « 💡 Proposition » dans le composeur puis
  # enregistrer le brouillon perdait le choix : le message publié ressortait sans
  # catégorie, et rien à l'écran n'avouait la perte.
  def change
    add_reference :drafts, :message_category, foreign_key: true
  end
end
