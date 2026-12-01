# Recherche insensible aux ACCENTS autant qu'à la casse.
#
# Personne ne tape « Grèce » dans un champ de recherche : on tape « grece ». Et sur
# un catalogue botanique dont les noms viennent de partout — Amélanchier, Élaeagnus,
# jujubé —, l'orthographe exacte est précisément ce qu'on vient chercher, pas ce
# qu'on est censé connaître.
#
# `unaccent()` replie les diacritiques des DEUX côtés de la comparaison : la colonne
# et le terme. La fonction n'étant pas indexable telle quelle, on l'applique aux
# recherches d'utilisateur (déjà en `%terme%`, donc hors index de toute façon), pas
# aux jointures ni aux clés.
module AccentInsensitive
  extend ActiveSupport::Concern

  class_methods do
    # Condition « une de ces colonnes contient ce terme », accents et casse ignorés.
    #
    #   where(*ilike_unaccent(%w[latin_name common_names_fr], "grece"))
    def ilike_unaccent(columns, term)
      pattern = "%#{sanitize_sql_like(term.to_s.strip)}%"
      sql = Array(columns).map { |column| "unaccent(#{column}) ILIKE unaccent(:accent_term)" }.join(" OR ")
      [ sql, { accent_term: pattern } ]
    end
  end
end
