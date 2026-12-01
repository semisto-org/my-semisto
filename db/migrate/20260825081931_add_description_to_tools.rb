# #808 — un lien externe du dock n'avait que son titre et son URL. Une DESCRIPTION
# optionnelle est ce qui distingue « Drive » de « le dossier partagé où vivent les
# devis 2026 » : sur un dock qui compte huit tuiles, c'est la différence entre
# reconnaître un lien et devoir l'ouvrir pour savoir ce qu'il est.
class AddDescriptionToTools < ActiveRecord::Migration[8.1]
  def change
    add_column :tools, :description, :text
  end
end
