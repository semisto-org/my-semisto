module MySemisto
  # P.2 — le CATALOGUE de la pépinière vu du portail membre. Résolution AU NIVEAU
  # DE CE PORO (jamais dans le contrôleur), miroir d'AccessibleActivities :
  #
  #  - CROSS-HUB par construction : les pépinières Semisto sont un RÉSEAU. Les
  #    modèles Nursery sont hub-scopés, mais le catalogue agrège les lots de TOUS
  #    les hubs (comme l'annuaire/Academy agrègent par member) — `scope_regime` est
  #    de la métadonnée, il n'ajoute aucun default_scope hub.
  #  - RÉSEAU SEMISTO UNIQUEMENT (bug Michael 2026-07-11) : seuls les lots des sites
  #    `nursery_type: "semisto"` sont au catalogue membre. Les sites partenaires
  #    (`partner`) sont gérés en back-office mais ne fuitent PAS au portail. La règle
  #    vit sur `StockBatch.in_member_catalog` (garde modèle) — le catalogue, le panier
  #    et la garde d'ajout la partagent (source de vérité unique).
  #  - Source : lots `available` OU `in_production`, non supprimés.
  #  - REGROUPEMENT par variété-sinon-espèce (invariant legacy §1).
  #  - NAVIGATION PAR USAGE (§3) : chaque groupe est classé dans une CATÉGORIE
  #    dérivée des attributs Planto (fruitiers / petits fruits / vivaces & aromatiques
  #    / grimpantes / autres). La recherche texte et les chips dispo restent des
  #    accélérateurs CLIENT (comme l'annuaire) — le serveur rend tout.
  class NurseryCatalog
    CATALOG_STATUSES = %w[available in_production].freeze

    # Ordre d'affichage des sections (usage). « others » = filet, toujours en fin.
    CATEGORY_ORDER = %i[fruit_trees small_fruits perennials climbers others].freeze

    def self.for(member = nil) = new(member)

    # Un lot est-il vendable au portail membre (réseau Semisto, statut catalogue,
    # non supprimé) ? SEUL point de vérité de l'appartenance au catalogue, réutilisé
    # par la garde d'ajout au panier (jamais deux définitions divergentes).
    def self.includes_batch?(stock_batch)
      return false if stock_batch.nil?

      Nursery::StockBatch.in_member_catalog.exists?(id: stock_batch.id)
    end

    def initialize(member = nil)
      @member = member
    end

    # Sections non vides, dans l'ordre d'usage : [[:fruit_trees, [PlantGroup, …]], …]
    def sections
      by_cat = groups.group_by(&:category)
      CATEGORY_ORDER.filter_map do |cat|
        list = by_cat[cat]
        next if list.blank?

        [ cat, list.sort_by { |g| g.sort_key } ]
      end
    end

    # Tous les groupes plante-vendable (variété-sinon-espèce), non triés.
    def groups
      @groups ||= build_groups
    end

    def any? = groups.any?
    # Au moins un lot réellement EN STOCK (sinon état vide saisonnier).
    def any_available? = batches.any? { |b| b.status == "available" }
    # Des groupes existent mais AUCUN n'est en stock (uniquement de la production).
    def only_upcoming? = any? && !any_available?

    # Période d'arrivée des prochains plants (état vide chaleureux §3) : plus proche
    # étiquette de dispo, sinon plus proche date en production. nil si rien.
    def upcoming_period
      upcoming = batches.select { |b| b.status == "in_production" }
      label = upcoming.map(&:availability_label).find(&:present?)
      return label if label.present?

      date = upcoming.filter_map(&:expected_availability_on).min
      date && I18n.l(date, format: "%B %Y")
    end

    # Détail d'une PLANTE (fiche-page) : le groupe variété-sinon-espèce ciblé, ou nil
    # (le contrôleur transforme nil en 404). `variety_id` optionnel.
    def plant(species_id, variety_id = nil)
      groups.find do |g|
        g.species&.id == species_id.to_i &&
          (variety_id.present? ? g.variety&.id == variety_id.to_i : g.variety.nil?)
      end
    end

    private

    def batches
      @batches ||= Nursery::StockBatch
        .in_member_catalog
        .includes(:species, :variety, :site, :container)
        .to_a
    end

    def build_groups
      batches.group_by { |b| b.variety_id ? [ :v, b.variety_id ] : [ :s, b.species_id ] }
             .filter_map { |_key, list| list.first.species && PlantGroup.new(list) }
    end
  end

  # Un GROUPE vendable du catalogue : une variété (ou, à défaut, une espèce) et tous
  # ses lots (multi-sites/formats). Porte l'affichage de la carte ET de la fiche.
  class PlantGroup
    MAX_CARD_FORMATS = 3

    # Ordre de PERTINENCE d'une photo « héro » de fiche : on privilégie une image
    # qui vend la plante — le port (silhouette réelle du sujet), puis le fruit, la
    # fleur, le feuillage, enfin une vue générale. Les rôles inconnus/nil tombent
    # en fin. Sert au choix de la photo de tête (modale) et à l'ordre de la galerie.
    PHOTO_ROLE_PRIORITY = %w[habit fruit flower foliage general].freeze

    attr_reader :batches

    def initialize(batches)
      @batches = batches
    end

    def species = batches.first.species
    def variety = batches.first.variety
    def subject = variety || species

    # ── Photos de la fiche (couche J) ────────────────────────────────────────────
    # Photos PERTINENTES du groupe : celles de la VARIÉTÉ si le groupe en est une et
    # qu'elle en porte, sinon celles de l'ESPÈCE (jamais un mélange — on ne montre
    # pas la photo d'un autre cultivar). Uniquement celles réellement affichables
    # (URL externe ou blob présent), triées par pertinence de rôle puis id (stable).
    # Mémoïsé : chargé UNE fois par groupe affiché (modale/fiche). Le catalogue
    # n'appelle jamais ceci → aucune requête photo pour les 400 lignes du tableau.
    def photos
      @photos ||= begin
        scope = (variety && variety.photos.to_a.presence) || species.photos.to_a
        scope.select { |p| p.display_url.present? }
             .sort_by { |p| [ PHOTO_ROLE_PRIORITY.index(p.role) || PHOTO_ROLE_PRIORITY.size, p.id ] }
      end
    end

    def lead_photo  = photos.first
    def has_photos? = photos.any?

    def latin_name = subject.latin_name
    def common_name = subject.primary_common_name

    # Clé stable de la fiche-page (species_id + variety_id éventuel).
    def species_id = species.id
    def variety_id = variety&.id
    def sort_key = (common_name.presence || latin_name).to_s.downcase

    # Clé DOM stable du GROUPE (badge « X au panier » de la ligne, maj live via
    # Turbo Stream depuis n'importe quel lot du groupe). Miroir de la clé de
    # regroupement (variété-sinon-espèce).
    def group_key = variety_id ? "v-#{variety_id}" : "s-#{species_id}"

    # Total au panier POUR CE GROUPE, tous lots confondus (cue de progression sur
    # la ligne du tableau — CDO). `quantities` = { batch_id => qté }.
    def cart_total(quantities) = batches.sum { |b| quantities[b.id].to_i }

    # Nombre de formats/lots proposés (dispo, sinon production) — « · N formats ».
    def formats_count = card_batches.size

    # ── Statut d'affichage (bandeau carte) ──────────────────────────────────────
    def available_batches   = batches.select { |b| b.status == "available" }
    def upcoming_batches     = batches.select { |b| b.status == "in_production" }
    def available? = available_batches.any?
    def upcoming? = !available? && upcoming_batches.any?
    # :available (vert) / :in_production (ambre) / :sold_out (gris)
    def status
      return :available if available?
      return :in_production if upcoming_batches.any?

      :sold_out
    end

    # Catégorie d'usage (dérivée de Planto).
    def category = NurseryCategories.category_for(species)

    # ── Prix ────────────────────────────────────────────────────────────────────
    def priced_batches = batches.select { |b| b.price_cents.to_i.positive? }
    def min_price_cents = priced_batches.map { |b| b.price_cents.to_i }.min
    def min_price_euros = min_price_cents && min_price_cents / 100.0

    # ── Formats (carte) : jusqu'à 3 (contenant · prix), + « et n autre(s) » ──────
    # On privilégie les lots réellement dispo, sinon la production.
    def card_batches
      (available_batches.presence || upcoming_batches).sort_by { |b| b.price_cents.to_i }
    end

    def visible_formats = card_batches.first(MAX_CARD_FORMATS)
    def extra_formats_count = [ card_batches.size - MAX_CARD_FORMATS, 0 ].max

    # ── Carte : UN stepper sur le format PAR DÉFAUT (§ CDO) ──────────────────────
    # Le lot dispo le moins cher = celui que le stepper de la carte ajoute. Les autres
    # formats/sites se composent sur la fiche (lien « n autres formats »).
    def available_by_price = available_batches.sort_by { |b| b.price_cents.to_i }
    def default_batch = available_by_price.first
    def other_available_count = [ available_batches.size - 1, 0 ].max

    # ── Dispo à venir (production) : étiquette OU date FR ────────────────────────
    def availability_hint
      b = upcoming_batches.min_by { |x| x.expected_availability_on || Date.new(9999) }
      return nil if b.nil?

      b.availability_label.presence || (b.expected_availability_on && I18n.l(b.expected_availability_on, format: "%-d %B %Y"))
    end

    # ── Disponibilités détaillées (fiche) : lots dispo groupés par site ──────────
    # Quantités masquées pour les sites `manual` (dispo oui/non).
    def sites_availability
      available_batches.group_by(&:site).map do |site, list|
        { site: site, batches: list.sort_by { |b| b.price_cents.to_i } }
      end
    end
  end
end
