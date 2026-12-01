module Plant
  # Ce que le catalogue SAIT, par opposition à ce que le schéma AFFIRME.
  #
  # 428 fiches sur 1113 n'ont jamais été renseignées : ni hauteur, ni emprise, ni
  # rusticité, ni récolte, ni description. Elles affichaient pourtant « Frais »,
  # « Autofertile », « Caduc », « Fasciculée » — les défauts de leurs colonnes,
  # indiscernables à l'écran d'une valeur constatée. *Lonicera implexa*, liane
  # méditerranéenne persistante, se présentait ainsi en « Arbre / Caduc / Frais /
  # Autofertile » : quatre affirmations, trois fausses. Pour un outil de
  # conception c'est pire que le silence — on plante en confiance à côté du réel.
  #
  # La règle vient de la mesure, pas de l'intuition : chez les 685 fiches
  # auditées les valeurs sont diversifiées et 91 à 98 % des dimensions sont
  # remplies ; chez les 428 autres, ces mêmes colonnes portent le défaut à 100 %
  # et tout le reste est vide. Donc **fiche non auditée + valeur exactement égale
  # au défaut de la colonne = jamais évaluée**.
  #
  # Le seul cas ambigu est la fiche non auditée dont la valeur coïncide par
  # hasard avec le défaut : elle se taira alors qu'elle savait. C'est le sens du
  # compromis — taire un savoir coûte une recherche, affirmer une ignorance coûte
  # une plantation.
  module Knowledge
    # Colonnes dont le défaut de schéma est indiscernable d'un constat.
    DEFAULTED_COLUMNS = %w[plant_type soil_moisture soil_richness fertility
                           pollination_type foliage_type life_cycle root_system
                           growth_rate watering_need forest_garden_zone].freeze

    # Colonnes jsonb : un tableau vide est un « on ne sait pas » sans ambiguïté.
    LIST_COLUMNS = %w[exposures edible_parts eco_services_provided eco_services_needed
                      harvest_months flowering_months fruiting_months soil_types
                      soil_ph propagation_methods planting_seasons transformations].freeze

    # Les douze critères qui décident d'une conception. La complétude d'une fiche
    # se juge là-dessus, pas sur les soixante colonnes du schéma : savoir la
    # couleur des fleurs ne dit pas si la plante tient sous un pommier.
    DESIGN_FIELDS = %w[plant_type height spread hardiness exposures soil_moisture
                       edible_parts harvest_months foliage_type life_cycle
                       fertility eco_services_provided].freeze

    DOCUMENTED_THRESHOLD = 9
    PARTIAL_THRESHOLD = 4

    # Une fiche a-t-elle été RENSEIGNÉE par quelqu'un ? Relue par Nova, ou pourvue
    # d'une mesure que personne n'invente (hauteur, emprise, rusticité). Le test
    # porte sur des colonnes SANS défaut : elles ne peuvent être remplies que
    # délibérément. Une fiche saisie à la main hors audit passe donc ce test —
    # sans quoi la règle punirait précisément ceux qui documentent.
    def self.assessed?(record)
      record.try(:audited_at).present? || record.try(:height_max_cm).present? ||
        record.try(:spread_max_cm).present? || record.try(:hardiness).present?
    end

    # Part au-delà de laquelle une valeur cesse d'être un constat.
    FILLER_SHARE = 0.6
    # En dessous de ce volume, aucune inférence : un petit catalogue (tests,
    # instance neuve) n'a pas de population de référence.
    FILLER_MIN_POPULATION = 20

    # La valeur « de remplissage » d'une colonne : celle que porte l'écrasante
    # majorité des fiches jamais renseignées. Sur `plant_type`, 318 des 398
    # coquilles portent « tree » (80 %) quand les fiches documentées n'en
    # comptent que 21 % — ce n'est pas une strate constatée, c'est la trace d'un
    # import qui a estampillé ce qu'il ne savait pas. Le défaut de schéma n'est
    # donc pas le seul masque : on lit l'autre DANS les données, comme
    # `Plant::Vocabulary` lit ses variantes, plutôt que de figer « tree » dans le
    # code où il pourrirait au premier ré-import.
    def self.filler_value(column)
      Rails.cache.fetch([ "plant-knowledge-filler", column.to_s, data_stamp ], expires_in: 1.hour) do
        population = ::Plant::Species.undocumented
        total = population.count
        if total >= FILLER_MIN_POPULATION
          value, count = population.group(column).order("count_all desc").limit(1).count.first
          count.to_f / total >= FILLER_SHARE ? value : nil
        end
      end
    end

    # Cette fiche sait-elle quelque chose sur ce critère ?
    def self.known?(record, field)
      field = field.to_s
      return record.height_max_cm.present? if field == "height"
      return record.spread_max_cm.present? if field == "spread"

      value = record[field]
      return false if empty_value?(value)
      return true unless DEFAULTED_COLUMNS.include?(field)
      return true if assessed?(record)

      value.to_s != record.class.column_defaults[field].to_s && value.to_s != filler_value(field).to_s
    end

    def self.empty_value?(value)
      return true if value.nil?
      return value.empty? if value.respond_to?(:empty?)

      false
    end

    Completeness = Struct.new(:known, :total, keyword_init: true) do
      def percent = total.zero? ? 0 : (100.0 * known / total).round

      def level
        return :documented if known >= DOCUMENTED_THRESHOLD
        return :partial if known >= PARTIAL_THRESHOLD

        :undocumented
      end

      def documented? = level == :documented
    end

    def self.completeness(record)
      Completeness.new(known: DESIGN_FIELDS.count { |f| known?(record, f) }, total: DESIGN_FIELDS.size)
    end

    # Combien de fiches n'ont AUCUNE information sur ce critère — le chiffre que
    # chaque filtre doit annoncer. Un filtre muet sur une colonne à moitié vide
    # donne l'illusion de chercher dans tout le catalogue tout en en masquant la
    # moitié.
    def self.unknown_count(field)
      Rails.cache.fetch([ "plant-knowledge-unknown", field.to_s, data_stamp ], expires_in: 1.hour) do
        unknown_scope(field).count
      end
    end

    # ISC-807 — les chantiers de complétion par genre : où une heure de travail
    # rapporte le plus. Classés par nombre de fiches non renseignées (un grand
    # genre troué d'abord) ; chaque ligne mène au tableur filtré sur le genre.
    def self.genus_workbench(limit: 12)
      Rails.cache.fetch([ "plant-knowledge-workbench", limit, data_stamp ], expires_in: 1.hour) do
        totals = ::Plant::Species.where.not(genus_id: nil).group(:genus_id).count
        documented = ::Plant::Species.documented.where.not(genus_id: nil).group(:genus_id).count
        rows = totals.map do |genus_id, total|
          { genus_id: genus_id, total: total, documented: documented.fetch(genus_id, 0) }
        end
        top = rows.sort_by { |r| -(r[:total] - r[:documented]) }.first(limit)
        # Données nues (pas d'objets AR dans le cache — Solid Cache sérialise).
        names = ::Plant::Genus.where(id: top.map { |r| r[:genus_id] }).pluck(:id, :latin_name, :common_name)
                              .to_h { |id, latin, common| [ id, [ latin, common ] ] }
        top.filter_map do |r|
          pair = names[r[:genus_id]] or next
          r.merge(latin_name: pair[0], common_name: pair[1], undocumented: r[:total] - r[:documented])
        end
      end
    end

    # Empreinte du catalogue : tout calcul mémoïsé se périme dès qu'une fiche bouge.
    def self.data_stamp = ::Plant::Species.maximum(:updated_at)&.to_i

    # La photographie d'ensemble que la home de Planto affiche : combien de
    # fiches savent de quoi elles parlent, et sur quels critères le catalogue se
    # tait le plus. Parcourt tout le catalogue une fois par heure (ou dès qu'une
    # fiche bouge), jamais à chaque affichage.
    def self.catalog_stats
      Rails.cache.fetch([ "plant-knowledge-stats", data_stamp ], expires_in: 1.hour) do
        levels = { documented: 0, partial: 0, undocumented: 0 }
        ::Plant::Species.find_each { |s| levels[completeness(s).level] += 1 }
        { total: levels.values.sum,
          levels: levels,
          unknown_by_field: DESIGN_FIELDS.index_with { |f| unknown_scope(f).count } }
      end
    end

    # Libellé FR d'un champ de fiche, où qu'il soit défini : critères de
    # conception (planto.fields), colonnes communes, sinon le nom humanisé.
    # Vit ici et non dans `PlantoHelper` seul, parce qu'il NOMME aussi un lot de
    # documentation (« Fiches muettes · Rusticité ») — et ce nom naît pareil
    # depuis l'écran et depuis l'API.
    def self.field_label(field)
      I18n.t("planto.fields.#{field}",
             default: [ :"planto.columns.common.#{field}", :"planto.columns.species.#{field}", field.to_s.humanize ])
    end

    def self.unknown_scope(field)
      field = field.to_s
      species = ::Plant::Species
      case field
      when "height" then species.where(height_max_cm: nil)
      when "spread" then species.where(spread_max_cm: nil)
      when "hardiness" then species.where(hardiness: [ nil, "" ])
      when *LIST_COLUMNS then species.where("jsonb_array_length(#{field}) = 0")
      when *DEFAULTED_COLUMNS
        masks = [ species.column_defaults[field], filler_value(field) ].compact.uniq
        species.where(field => [ nil, "" ]).or(species.undocumented.where(field => masks))
      else species.where(field => [ nil, "" ])
      end
    end
  end
end
