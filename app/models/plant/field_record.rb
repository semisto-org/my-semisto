module Plant
  # Ce que le terrain dit d'une espèce — l'agrégat qu'on affiche sur sa fiche.
  #
  # Un concepteur ne veut pas la liste de 47 spécimens : il veut savoir si, chez
  # nous, cette plante a été mise en terre, où, depuis quand, et si elle a tenu.
  # Tout ce qui n'est pas renseigné (l'état sanitaire l'est sur 3 % des lignes)
  # se tait au lieu de produire un taux de survie inventé.
  class FieldRecord
    MAX_PLACES = 5

    attr_reader :specimens

    def initialize(species)
      @specimens = ::Plant::Specimen.where(species_id: species.id).to_a
    end

    def any? = specimens.any?

    # On compte des PLANTS, pas des lignes : une ligne peut porter « 12 pieds ».
    def plant_count = specimens.sum { |s| s.quantity.to_i.positive? ? s.quantity.to_i : 1 }

    def planted = specimens.reject(&:planned?)

    def places = specimens.filter_map(&:place).tally.sort_by { |_place, n| -n }

    def top_places = places.first(MAX_PLACES)

    def other_places_count = [ places.size - MAX_PLACES, 0 ].max

    def first_planted_on = specimens.filter_map(&:planted_on).min

    def last_planted_on = specimens.filter_map(&:planted_on).max

    # Ce qu'on sait de leur devenir — jamais présenté comme un taux : sur cette
    # donnée, l'immense majorité des lignes ne dit rien.
    def gone_count = specimens.count(&:gone?)

    def health_known = specimens.reject { |s| s.health_status.blank? }

    def healthy_count = health_known.count { |s| s.health_status == "Sain" }

    def planned_count = specimens.count(&:planned?)
  end
end
