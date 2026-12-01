# 7b.4-V1 T3 (ISC-494/497) — le référentiel agronomique serveur des densités de
# plantation par strate (plants/m², PRD §6.12). Deux consommateurs : la règle
# d'alerte `Densité` (hors plage) et le pré-remplissage de quantité au drop
# (densité par défaut × surface). L'aquatique, hors prototype, n'a pas de plage :
# pas d'alerte, défaut neutre.
module StrataDensity
  RANGES = {
    "canopy" => 0.01..0.1,
    "sub_canopy" => 0.05..0.6,
    "shrub" => 0.2..2.0,
    "herbaceous" => 0.3..3.0,
    "ground_cover" => 3.0..12.0,
    "vine" => 0.02..0.2,
    "root" => 1.0..10.0
  }.freeze

  def self.range_for(strata) = RANGES[strata]

  # Défaut de saisie quand l'item n'a pas de densité cible : le milieu
  # GÉOMÉTRIQUE de la plage — les plages s'étalent sur un ordre de grandeur,
  # une moyenne arithmétique collerait au plafond.
  def self.default_for(strata)
    range = RANGES[strata]
    return 1.0 unless range
    Math.sqrt(range.min * range.max).round(2)
  end
end
