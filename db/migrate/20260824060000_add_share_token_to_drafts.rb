class AddShareTokenToDrafts < ActiveRecord::Migration[8.1]
  # #789 — le jeton de partage d'un brouillon. `null` par défaut et généré À LA
  # DEMANDE : un brouillon qu'on n'a jamais donné à relire ne porte pas de jeton,
  # donc il n'y a rien à deviner. L'index est unique — un jeton désigne un seul
  # brouillon, c'est ce qui rend la garde lisible.
  def change
    add_column :drafts, :share_token, :string
    add_index :drafts, :share_token, unique: true
  end
end
