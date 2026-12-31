module Plant
  # Recherche d'espèces pour un concepteur de jardins-forêts.
  #
  # Le choix des facettes vient d'un audit du catalogue réel (1113 espèces) plutôt
  # que du schéma : un filtre sur une colonne vide à 95 % est un piège, il donne
  # l'impression de chercher alors qu'il masque tout. On ne retient donc que des
  # critères à la fois RENSEIGNÉS et STRUCTURANTS pour la conception : la strate,
  # ce qui se mange, l'exposition, l'humidité du sol, la rusticité, la hauteur, les
  # services rendus au système, le mois de récolte, le feuillage, le cycle et la
  # pollinisation.
  #
  # Chaque filtre passe par `Plant::Vocabulary`, qui traduit une clé canonique en
  # toutes les écritures présentes en base (`sun` retrouve aussi `S` et « Soleil »).
  # Sans cette couche, filtrer « mi-ombre » perdrait un cinquième des fiches.
  class SpeciesSearch
    FACET_PARAMS = %i[plant_type exposures edible_parts eco_services_provided
                      soil_moisture foliage_type life_cycle fertility].freeze

    FLAGS = %i[edible_only documented_only native_only exclude_invasive with_varieties].freeze

    attr_reader :params

    def initialize(params = {})
      @params = params || {}
    end

    def results
      scope = ::Plant::Species.includes(:genus).all
      scope = scope.matching(query) if query.present?
      FACET_PARAMS.each { |facet| scope = apply_facet(scope, facet) }
      scope = apply_hardiness(scope)
      scope = apply_height(scope)
      scope = apply_harvest_months(scope)
      apply_sort(apply_flags(scope))
    end

    def query = params[:q].to_s.strip

    # Valeurs cochées d'une facette, nettoyées de ce qui n'est pas au vocabulaire
    # (une clé inventée dans l'URL ne doit pas silencieusement tout filtrer).
    def selected(facet)
      Array(params[facet]).map(&:to_s).select { |v| ::Plant::Vocabulary.keys(facet).include?(v) }
    end

    def selected_months = Array(params[:harvest_months]).map(&:to_s) & ::Plant::Vocabulary::MONTH_KEYS

    def hardiness_zone = params[:zone].presence&.to_i

    def height_max_m = params[:height_max].presence&.to_f

    def flag?(name) = params[name].to_s == "1"

    # Y a-t-il au moins un critère actif ? Sert à proposer « Tout effacer ».
    def filtered?
      query.present? || hardiness_zone || height_max_m || selected_months.any? ||
        FACET_PARAMS.any? { |f| selected(f).any? } ||
        FLAGS.any? { |f| flag?(f) }
    end

    def active_filter_count
      FACET_PARAMS.sum { |f| selected(f).size } + selected_months.size +
        (hardiness_zone ? 1 : 0) + (height_max_m ? 1 : 0) +
        FLAGS.count { |f| flag?(f) }
    end

    private

    # Une facette cochée sur plusieurs valeurs est un OU (« soleil OU mi-ombre ») :
    # un concepteur élargit sa recherche en cochant, il ne la restreint pas.
    def apply_facet(scope, facet)
      keys = selected(facet)
      return scope if keys.empty?

      variants = keys.flat_map { |k| ::Plant::Vocabulary.variants_in_data(facet, k) }.uniq
      return scope.none if variants.empty?

      column = ::Plant::Vocabulary.column(facet)
      if ::Plant::Vocabulary.multi?(facet)
        # `?|` = le tableau jsonb contient au moins une des écritures données.
        # Le nom de colonne ne peut pas être lié en paramètre (PostgreSQL ne lie
        # que des valeurs) : il est donc vérifié contre les colonnes réelles puis
        # cité, comme dans `Plant::Vocabulary.jsonb_values_sql`. Les variantes,
        # elles, restent liées — c'est la partie qui vient de l'utilisateur.
        name = column.to_s
        raise ArgumentError, "colonne inconnue : #{name}" unless ::Plant::Species.column_names.include?(name)

        cite = ::Plant::Species.connection.quote_column_name(name)
        scope.where("#{cite} ?| array[:variants]", variants: variants)
      else
        scope.where(column => variants)
      end
    end

    # « Rustique jusqu'à la zone N » = zone de la plante ≤ N. Les fiches sans
    # rusticité renseignée sortent du résultat : sur ce critère précis, une donnée
    # absente n'est pas une réponse.
    def apply_hardiness(scope)
      zone = hardiness_zone
      return scope unless zone

      variants = ::Plant::Vocabulary.hardiness_variants_up_to(zone)
      variants.empty? ? scope.none : scope.where(hardiness: variants)
    end

    # Hauteur adulte : on compare au maximum annoncé, c'est lui qui décide si la
    # plante tient sous un pommier.
    def apply_height(scope)
      max = height_max_m
      return scope unless max

      scope.where(height_max_cm: ..(max * 100).round).where.not(height_max_cm: nil)
    end

    def apply_harvest_months(scope)
      months = selected_months
      return scope if months.empty?

      variants = months.flat_map { |m| ::Plant::Vocabulary.month_variants_in_data("harvest_months", m) }.uniq
      variants.empty? ? scope.none : scope.where("harvest_months ?| array[:v]", v: variants)
    end

    def apply_flags(scope)
      scope = scope.edible_documented if flag?(:edible_only)
      # « Seulement les fiches renseignées » : 428 fiches du catalogue n'ont jamais
      # été évaluées et n'affichent que des défauts de schéma (cf. Plant::Knowledge).
      scope = scope.documented if flag?(:documented_only)
      scope = scope.where(is_native_belgium: true) if flag?(:native_only)
      scope = scope.where(is_invasive: false) if flag?(:exclude_invasive)
      scope = scope.where(id: ::Plant::Variety.select(:species_id)) if flag?(:with_varieties)
      scope
    end

    # L'ordre est toujours alphabétique : sur un référentiel botanique, le nom
    # latin EST l'index — c'est ainsi qu'un concepteur retrouve une plante qu'il
    # connaît déjà, et aucun autre tri ne s'est révélé utile à l'usage.
    def apply_sort(scope) = scope.alphabetical
  end
end
