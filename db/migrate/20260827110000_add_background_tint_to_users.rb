class AddBackgroundTintToUsers < ActiveRecord::Migration[8.1]
  # #894 — la teinte de fond, PERSONNELLE.
  #
  # Sur `users` et non sur `memberships` : la préférence appartient à la personne,
  # pas à son rôle dans un hub. Michael qui bascule de Wallonie à Catalunya garde
  # son fond — c'est une commodité de confort visuel, elle ne change pas de sens
  # en changeant de hub.
  #
  # La colonne stocke la CLÉ de la teinte (« brume », « mousse »), jamais son
  # hexadécimal. Deux raisons, et la seconde est la vraie : une clé se valide
  # contre une palette fermée, un hexadécimal ne se valide contre rien ; et le
  # jour où une teinte est retouchée, on change une constante, pas une colonne
  # de toutes les lignes.
  #
  # `nil` = le fond par défaut de l'app. C'est un état, pas une absence de
  # réglage : le retour au défaut consiste à remettre `nil`.
  def change
    add_column :users, :background_tint, :string
  end
end
