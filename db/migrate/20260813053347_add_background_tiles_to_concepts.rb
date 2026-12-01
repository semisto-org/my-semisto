# La pyramide de tuiles du fond de plan (issue #709). L'état vit en jsonb parce
# qu'il est UN état de génération, pas des données de domaine : rien ne le
# requête, rien ne le joint — la vue et l'endpoint de tuiles le lisent d'un bloc.
# `{}` = ce concept n'est pas tuilé, et c'est le cas de l'immense majorité.
class AddBackgroundTilesToConcepts < ActiveRecord::Migration[8.1]
  def change
    add_column :concepts, :background_tiles, :jsonb, default: {}, null: false
  end
end
