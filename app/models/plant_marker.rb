class PlantMarker < ApplicationRecord
  include Recordable

  # ISC-26 — le marqueur peut pointer un item de la PALETTE du même projet :
  # l'espèce cesse d'être du texte libre, elle devient la référence chiffrable
  # de la palette (et, via elle, le catalogue Planto). Nullable — un designer
  # pose souvent un marqueur avant de trancher l'espèce. L'appartenance au
  # même projet est gardée sur la SPINE (Recording#marker_item_in_project) :
  # web et API composent par le même chemin.
  belongs_to :palette_item, optional: true

  validates :x, :y, presence: true
  # F4 — le numéro se saisit à la main sur les terrains déjà numérotés. Entier
  # positif ou rien ; l'UNICITÉ n'est pas imposée (renuméroter un plan passe par
  # des états transitoires — échanger 12 et 13 exige de poser deux fois 12), le
  # panneau signale simplement les collisions.
  validates :number, numericality: { only_integer: true, greater_than: 0 }, allow_nil: true

  # Le prochain numéro libre d'un design — les numéros courent sur le PLAN,
  # patches et sujets isolés confondus : c'est un plan de plantation, pas deux.
  def self.next_number_for(bucket_id)
    (joins(:recording).where(recordings: { bucket_id: bucket_id }).maximum(:number) || 0) + 1
  end

  # ── #1324 — LE CERCLE D'UN PLANT EST SON HOUPPIER ATTENDU ──────────────────
  #
  # « Le cercle que tu as autour des plantes, c'est censé représenter le houppier
  # à terme. Le tilleul, par exemple, on devrait pouvoir dire : fais-nous un
  # houppier de tant de mètres » (Michael, 2026-09-19). Le cercle du plan ne
  # mesurait rien : un rayon de 9 px monde, le même pour un chêne et pour une
  # ciboulette. La colonne, elle, existait depuis l'import legacy — personne ne
  # l'écrivait ni ne la lisait.
  #
  # `diameter_cm` est le DIAMÈTRE à terme, en centimètres entiers (l'écriture de
  # l'import et de l'API). 50 m est le plafond : c'est le plus large houppier
  # d'Europe, et au-delà la saisie est une faute de frappe (60 au lieu de 6).
  # La garde est ici, au MODÈLE, et non au contrôleur : l'API polymorphe compose
  # des PlantMarker sans jamais passer par `Conception::PlantMarkersController`.
  MAX_DIAMETER_CM = 5_000
  validates :diameter_cm,
            numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: MAX_DIAMETER_CM },
            allow_nil: true

  # Le terrain se parle en MÈTRES ; la colonne garde des centimètres entiers.
  # Vide vaut « pas de valeur » — jamais zéro, qui serait un houppier nul.
  def diameter_m = diameter_cm && (diameter_cm / 100.0)

  def diameter_m=(value)
    self.diameter_cm = value.blank? ? nil : (value.to_f * 100).round
  end

  # La PROPOSITION, jamais une valeur posée en silence : la moyenne mesurée de
  # l'espèce quand la palette en tient une, le défaut de strate sinon — et la
  # source se dit (`indicative?`), comme partout ailleurs dans `PlantGrowth`.
  # Sans item de palette, l'espèce est encore du texte libre : rien à proposer.
  def proposed_crown
    item = palette_item
    return nil if item.nil?
    PlantGrowth.spread(strata: item.strata, species: item.species)
  end

  def proposed_diameter_m = proposed_crown&.metres

  def left_pct = (x.to_f * 100).round(2)
  def top_pct  = (y.to_f * 100).round(2)

  # Le nom à afficher : l'item de palette fait foi quand il est là (c'est lui
  # qui porte le rattachement Planto), la saisie libre sinon.
  def display_species = palette_item&.name.presence || species_name

  # F1 — un sujet isolé est un plant dont le parent spine est la SCÈNE et non un
  # patch. La distinction ne vit nulle part ailleurs : pas de colonne, pas de
  # drapeau à tenir en cohérence — le parent EST la vérité.
  def isolated? = recording&.parent&.recordable_type == "Concept"
end
