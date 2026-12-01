# « grece » doit trouver « Grèce ». Chercher en tapant les accents est un réflexe
# que personne n'a — surtout sur un catalogue botanique où les noms viennent de
# partout (Amélanchier, Élaeagnus, Zizyphus jujubé) et où l'orthographe exacte est
# précisément ce qu'on vient chercher.
#
# `unaccent` est l'extension standard de PostgreSQL pour ça : elle replie les
# diacritiques (é→e, ï→i, ñ→n) à la comparaison, sans toucher aux données.
class EnableUnaccent < ActiveRecord::Migration[8.1]
  def change
    enable_extension "unaccent"
  end
end
