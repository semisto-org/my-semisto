class AddColorToVaults < ActiveRecord::Migration[8.1]
  # ISC-154 — la palette de couleurs des actions de masse. La couleur appartient
  # au dossier lui-même (un `Vault` recordable), pas à la sélection qui la pose :
  # elle survit donc à toute autre façon de la choisir (ISC-153, dossiers).
  # `nil` = aucune couleur, la première pastille barrée de la palette Basecamp.
  def change
    add_column :vaults, :color, :string
  end
end
