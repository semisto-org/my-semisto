module MySemisto
  # P.2 — NAVIGATION PAR USAGE (§3). Classe une espèce Planto dans une catégorie
  # d'usage du catalogue, dérivée de ses attributs RÉELS (jamais de champ inventé) :
  # `plant_type`, `strate`, `life_cycle`, `edible_rating`. « others » est le filet :
  # tout ce qui n'entre dans aucune catégorie franche (ornemental, support, non
  # comestible) y tombe — jamais d'erreur, toujours une place.
  module NurseryCategories
    CATEGORIES = %i[fruit_trees small_fruits perennials climbers others].freeze

    module_function

    def category_for(species)
      return :others if species.nil?
      return :climbers if species.plant_type == "climber" || species.strate == "vine"

      edible = species.edible_rating.present?
      case species.plant_type
      when "tree"
        edible ? :fruit_trees : :others
      when "shrub", "small-shrub"
        edible ? :small_fruits : :others
      when "herbaceous", "ground-cover"
        species.life_cycle == "perennial" ? :perennials : :others
      else
        :others
      end
    end
  end
end
