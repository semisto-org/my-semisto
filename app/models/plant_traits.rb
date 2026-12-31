# Réponse 12 de Michael (2026-08-12) — « Taille et Productivité se LISENT dans
# Planto plutôt que de se ressaisir. »
#
# Ces deux colonnes de la palette étaient des champs libres qu'on retapait
# specimen par specimen, alors que le catalogue les porte déjà : 339 espèces
# disent leurs mois de taille, 458 variétés leur productivité. Retaper, c'est
# fabriquer une seconde vérité qui divergera de la première.
#
# La règle est celle du prix (vague devis) : ce qu'on écrit à la main GAGNE
# toujours — le catalogue dit ce qu'il sait de l'espèce, le designer dit ce
# qu'il fera sur CE terrain —, et l'écran dit d'où vient chaque valeur.
module PlantTraits
  module_function

  Stroke = Struct.new(:value, :source, keyword_init: true) do
    def typed? = source == :typed
    def from_catalogue? = %i[species variety].include?(source)
    def known? = value.present?
    # Le libellé d'origine, pour que l'écran ne fasse jamais passer une donnée
    # d'espèce pour une décision de chantier.
    def origin_label
      return nil unless from_catalogue?
      I18n.t("conceptio.editor.palette.traits.from_#{source}")
    end
  end

  NOTHING = Stroke.new(value: nil, source: nil).freeze

  # La taille. Le catalogue sait QUAND on taille, pas comment : c'est déjà ce
  # qui manque à une liste de chantier. Le geste s'écrit à la main par-dessus
  # quand le designer a mieux à dire (« 1/3 des vieux bois chaque hiver »).
  def pruning(item)
    item.pruning.present? ? Stroke.new(value: item.pruning, source: :typed) : catalogue_pruning(item)
  end

  def catalogue_pruning(item)
    months = readable_months(item.species&.pruning_months)
    return NOTHING if months.empty?
    # Les mois s'écrivent en minuscules dans une phrase française.
    Stroke.new(value: I18n.t("conceptio.editor.palette.traits.pruning_months", months: months.join(", ").downcase),
              source: :species)
  end

  # La productivité est une propriété de CULTIVAR — « élevée », « moyenne à
  # élevée » —, pas d'espèce : Planto ne la porte que sur la variété, et c'est
  # juste. Un specimen rattaché à l'espèce seule n'en hérite donc pas.
  def productivity(item)
    item.productivity.present? ? Stroke.new(value: item.productivity, source: :typed) : catalogue_productivity(item)
  end

  def catalogue_productivity(item)
    from_variety = item.variety&.productivity
    from_variety.present? ? Stroke.new(value: from_variety, source: :variety) : NOTHING
  end

  # La valeur qui vaut : saisie d'abord, catalogue ensuite. C'est elle qui part
  # à l'export — la liste de chantier doit porter le savoir, pas le trou.
  def for(item, key)
    case key.to_s
    when "pruning" then pruning(item)
    when "productivity" then productivity(item)
    else NOTHING
    end
  end

  # Ce que le CATALOGUE sait, saisie ou pas : l'écran le montre même quand le
  # designer a écrit par-dessus, pour qu'on voie ce qu'on a écarté.
  def catalogue_for(item, key)
    case key.to_s
    when "pruning" then catalogue_pruning(item)
    when "productivity" then catalogue_productivity(item)
    else NOTHING
    end
  end

  # Les mois du catalogue sont écrits de six façons (`["avril","mai"]`,
  # `["mar","apr"]`, `[3]`, `[11,12,1,2]`, `["july"]`…). On les fait passer par
  # le vocabulaire canonique — celui-là même qui rattrape les vagues d'import —
  # et on GARDE L'ORDRE de la source : « nov, dec, jan, feb » est une fenêtre
  # d'hiver, la trier par numéro de mois la casserait en deux.
  def readable_months(raw)
    Array(raw).filter_map { |month| Plant::Vocabulary.canonical_month(month) }
              .uniq
              .map { |key| Plant::Vocabulary.month_label(key) }
  end
end
