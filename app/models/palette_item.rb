class PaletteItem < ApplicationRecord
  include Recordable

  # The 8 food-forest strata (7 classic + aquatic).
  STRATA = %w[canopy sub_canopy shrub herbaceous ground_cover vine root aquatic].freeze

  # PRD §6.2 — le statut par specimen alimente la règle d'alerte `Statut` et
  # filtre le rail Concept ; un écarté reste en palette (mémoire des choix).
  STATUSES = %w[proposed validated discarded].freeze

  # Défaut raisonné du drawer pépinière (ISC-491) : la strate se déduit du
  # port de la plante (Planto), le designer ajuste ensuite.
  STRATA_BY_PLANT_TYPE = {
    "tree" => "canopy", "shrub" => "shrub", "small-shrub" => "shrub",
    "herbaceous" => "herbaceous", "climber" => "vine", "ground-cover" => "ground_cover"
  }.freeze

  def self.strata_for_plant_type(plant_type) = STRATA_BY_PLANT_TYPE.fetch(plant_type.to_s, "shrub")

  # ISC-221 — rattachement au catalogue botanique INTERNE (Planto). Nullable, et la
  # saisie libre reste : un designer note souvent une espèce avant qu'elle n'existe
  # au catalogue ; lui refuser la saisie bloquerait son travail. Le stub
  # `external_variety_id` est déprécié — il n'a jamais eu de consommateur externe.
  belongs_to :variety, class_name: "Plant::Variety", optional: true
  # Rattachement à l'ESPÈCE quand le designer a choisi l'espèce et non l'un de
  # ses cultivars. L'association s'appelle `plant_species` et non `species` :
  # `species` est la LECTURE (variété d'abord, espèce ensuite), et c'est elle que
  # lisent les colonnes botaniques, les badges de fonctions et le moteur de
  # croissance.
  belongs_to :plant_species, class_name: "Plant::Species", foreign_key: :species_id, optional: true

  validates :strata, inclusion: { in: STRATA }
  validates :status, inclusion: { in: STATUSES }
  validates :name, presence: true
  validates :target_density, numericality: { greater_than: 0 }, allow_nil: true

  # Quand la variété est connue, c'est ELLE qui fait foi pour le nom latin : deux
  # items rattachés à la même variété ne doivent pas s'écrire différemment.
  before_validation :adopt_variety_name, if: -> { variety_id_changed? && variety }

  def unit_price_euros = unit_price_cents.to_i / 100.0
  def strata_label = self.class.strata_label(strata)

  # Sans strate, `I18n.t("strata.")` ramène le HASH de toutes les strates : la
  # ligne d'un specimen legacy sans strate affichait « {:canopy=>"Canopée", … } »
  # à l'écran. On dit plutôt qu'on ne sait pas.
  def self.strata_label(strata)
    return I18n.t("strata.unknown", default: "Strate non renseignée") if strata.blank?
    I18n.t("strata.#{strata}", default: strata)
  end

  # Les colonnes botaniques sont LUES de Planto (principe « une donnée, une
  # maison ») — jamais copiées ici. Nil hors catalogue : la vue affiche « — ».
  def species = variety&.species || plant_species

  # Badges « Fonctions » de la vue Sélection (PRD §6.2) — abréviation, clé de
  # libellé. Mapping sur les données Planto RÉELLES ; BRF/Bois/Aromatique
  # attendent leurs champs (ISA, enrichissements §8).
  FUNCTION_BADGES = [
    [ "Fr", "fruit", ->(s) { s.edible? } ],
    [ "N₂", "nitrogen", ->(s) { s.eco_services_provided.include?("nitrogen") } ],
    [ "Me", "mellifere", ->(s) { s.eco_services_provided.include?("mellifere") } ],
    [ "Po", "pollinators", ->(s) { s.eco_services_provided.include?("beneficial-insects") } ],
    [ "Bm", "biomass", ->(s) { s.eco_services_provided.include?("organic-matter") } ],
    [ "Md", "medicinal", ->(s) { s.medicinal_rating.present? } ],
    [ "Cs", "ground_cover", ->(s) { s.eco_services_provided.include?("ground-cover") } ]
  ].freeze

  def function_badges
    return [] unless species
    FUNCTION_BADGES.select { |_, _, test| test.call(species) }.map { |abbr, key, _| [ abbr, key ] }
  end

  # Espacement (cm) dérivé de la densité cible : 100/√d — la colonne calculée
  # de la vue Quantités.
  def spacing_cm
    d = target_density&.to_f
    return nil if d.nil? || d <= 0
    (100 / Math.sqrt(d)).round
  end

  def proposed? = status == "proposed"
  def discarded? = status == "discarded"
  def status_label = I18n.t("conceptio.item_statuses.#{status}", default: status)

  # Le nom qui parle aux humains — le commun quand il existe, le latin sinon.
  def display_name = common_name.presence || name

  # CE QU'ON LIVRE, sur un document qui engage.
  #
  # « Châtaignier — 14,10 € » ne dit pas ce qu'on vend : un racine nue 150/175 et
  # un conteneur de 15 L n'ont ni le même prix ni la même reprise. Un devis dont
  # la ligne ne porte ni le nom botanique ni le conditionnement est un devis que
  # le client ne peut pas comparer et que la pépinière ne peut pas honorer.
  # Ce qui manque est simplement tu — on n'invente pas un calibre.
  def quote_description
    latin = name.presence
    parts = [ display_name ]
    parts << "(#{latin})" if latin && latin != display_name
    [ parts.join(" "), conditioning.presence ].compact.join(" — ")
  end

  # V1.x T7 (ISC-528) — ce qu'on cherche à la pépinière quand on veut REMPLACER
  # cette plante : le GENRE d'abord (les vrais voisins d'une plante sont ses
  # cousines), à défaut son nom. Chercher le nom complet ne ramènerait qu'elle.
  def search_seed
    latin = variety&.species&.latin_name.presence || name.to_s
    latin.split(/\s+/).first.presence || display_name
  end

  # ISC-497 — quantité pré-remplie au drop : densité cible du specimen (sinon
  # défaut de sa strate) × surface du patch. La quantité reste la saisie maître
  # (D5) : ce n'est qu'un point de départ, arrondi à un plant au minimum.
  def default_quantity_for(patch)
    area = patch.area_m2
    return 1 if area.nil? || area.zero?
    density = target_density&.to_f || StrataDensity.default_for(strata)
    [ (density * area).round, 1 ].max
  end

  # Rattachée au catalogue, ou simple saisie libre ? La distinction se lit à
  # l'écran : une palette entièrement rattachée est chiffrable et commandable.
  # « Rattaché au catalogue » vaut pour une variété COMME pour une espèce : dans
  # les deux cas la fiche botanique est lisible et le specimen n'est pas du texte
  # libre.
  def catalogued? = variety_id.present? || species_id.present?

  # ── Parité interface ↔ API — LA FICHE D'UN SPECIMEN, au modèle ─────────────
  #
  # Ces règles vivaient dans `Conception::PaletteItemsController` (T3/T4, F8,
  # ISC-570) ; l'API (`PATCH/DELETE /api/v1/conception/palette_items/{id}`) les
  # appelle aussi. Une seule écriture, deux portes.

  # T3/T4 (ISC-489/490/494) — les cellules du tableur vivant.
  EDITABLE_FIELDS = %w[
    status target_density quantity common_name strata supplier conditioning lead_time
    planting_period soil_preparation protection pruning first_year_watering
    recurring_care productivity notes
  ].freeze

  # F8 — le rattachement botanique se change APRÈS coup. Trois clés, jamais
  # mêlées aux champs métier : elles réécrivent le nom latin, donc l'identité.
  BOTANICAL_KEYS = %w[variety_id species_id cultivar].freeze

  # Écrit la fiche (cellules + prix en euros + rattachement botanique), puis
  # réaligne le titre du recording — la recherche, l'activité et la corbeille
  # doivent dire « Rubus idaeus 'Fallgold' » dès que le plan le dit.
  def reviser_fiche!(attrs)
    attrs = attrs.to_h.stringify_keys
    changes = attrs.slice(*EDITABLE_FIELDS)
    changes["unit_price_cents"] = (attrs["unit_price_euros"].to_f * 100).round unless attrs["unit_price_euros"].nil?
    changes["target_density"] = nil if changes["target_density"] == ""
    # `quantity` est `null: false, default: 1` : vidé au clavier, il arrive en
    # chaîne vide, qu'ActiveRecord traduirait en `nil` — une violation NOT NULL
    # (une 500, pas un 422). Une cellule vidée revient au défaut de la colonne.
    changes["quantity"] = 1 if changes["quantity"].is_a?(String) && changes["quantity"].strip.empty?
    relink_botanical!(attrs) if (attrs.keys & BOTANICAL_KEYS).any?
    update!(changes)
    recording.update!(title: display_name) if recording && recording.title != display_name
  end

  # Quatre gestes, un seul chemin d'écriture : préciser la variété du catalogue,
  # revenir à une espèce, nommer un cultivar ABSENT du catalogue (la convention
  # `Rubus idaeus 'Fallgold'`), ou — clé présente et VIDE — revenir à l'espèce.
  def relink_botanical!(attrs)
    attrs = attrs.to_h.stringify_keys
    if attrs["variety_id"].present?
      chosen = Plant::Variety.find(attrs["variety_id"])
      self.variety = chosen                           # `adopt_variety_name` pose le latin complet
      self.plant_species = chosen.species if chosen.species
    elsif attrs["species_id"].present?
      chosen = Plant::Species.find(attrs["species_id"])
      self.variety = nil
      self.plant_species = chosen
      self.name = chosen.latin_name
      self.common_name = chosen.common_names_fr.to_s.split(",").first&.strip if common_name.blank?
    elsif attrs["cultivar"].present?
      self.variety = nil
      self.name = "#{botanical_base} '#{attrs["cultivar"].to_s.strip.delete("'").delete('"')}'"
    elsif attrs.key?("variety_id")
      self.variety = nil
      self.name = plant_species&.latin_name.presence || botanical_base
    end
  end

  # Le latin de l'espèce quand elle est connue, sinon le nom du specimen
  # débarrassé de son cultivar (« Rubus idaeus 'Fallgold' » → « Rubus idaeus »).
  def botanical_base = species&.latin_name.presence || name.to_s.split(" '").first.to_s.strip

  # ISC-570 — ce qui RETIENT un specimen dans le projet : composé, placé, ou au
  # registre de suivi. `{ "composed" => 3, … }`, zéros exclus. Retirer la ligne
  # de palette laisserait des compositions et des plants pointant un specimen
  # disparu : c'est au designer de les défaire d'abord.
  def usages
    { "composed" => PatchItem.where(palette_item_id: id).count,
      "placed" => PlantMarker.joins(:recording).where(palette_item_id: id, recordings: { status: "active" }).count,
      "recorded" => PlantRecord.where(palette_item_id: id).count }.select { |_cle, n| n.positive? }
  end

  private

  def adopt_variety_name
    # Le latin COMPLET (« Ribes nigrum 'Titania' ») — jamais le seul cultivar
    # court que porte souvent le catalogue.
    self.name = variety.full_latin_name
    self.common_name = variety.common_names_fr.presence if common_name.blank?
  end
end
