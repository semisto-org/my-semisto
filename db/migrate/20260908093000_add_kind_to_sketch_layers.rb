# #752 — un calque de croquis dit désormais D'OÙ vient son trait : la main
# (`sketch`, tout ce qui existe) ou les pieds (`track`, un arpentage GPS).
#
# Un champ neuf plutôt qu'une convention de nom : le nom est renommable par
# l'utilisateur, et un genre déduit d'un libellé se perd au premier renommage.
# Le défaut `sketch` reprend l'existant sans backfill — chaque ligne déjà en
# base est bien un croquis à main levée.
class AddKindToSketchLayers < ActiveRecord::Migration[8.1]
  def change
    add_column :sketch_layers, :kind, :string, null: false, default: "sketch"
  end
end
