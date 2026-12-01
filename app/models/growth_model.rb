# 7b.4-V1.x T5 (ISC-524, PRD §6.6) — le modèle de croissance de la vue
# temporelle. Assumé SIMPLE et déclaré indicatif partout où il s'affiche : il
# répond à « à quoi ressemblera ce patch dans 8 ans ? », pas à « combien de
# kilos exactement ».
#
# Trois formules, toutes du PRD :
#   • fraction de maturité : logistique k=5,2 · c=0,42 sur le délai de maturité
#   • rayon de canopée      : (largeur adulte / 2) × fraction
#   • couvert d'un patch    : 1 − exp(−Σ densité·π·r²)   (recouvrement poissonien)
#
# Le couvert global est pondéré PAR LES SURFACES, pas par le nombre de patches :
# un patch de 300 m² fermé et un patch de 5 m² ouvert ne pèsent pas pareil.
module GrowthModel
  module_function

  K = 5.2
  C = 0.42

  # Fraction de la taille adulte atteinte à l'année `year`. Bornée [0, 1] : une
  # plante ne dépasse pas sa taille adulte, et l'année 0 n'est pas négative.
  def maturity_fraction(year, maturity_years)
    years = maturity_years.to_f
    return 0.0 if year.to_f <= 0 || years <= 0

    t = year.to_f / years
    raw = 1.0 / (1.0 + Math.exp(-K * (t - C)))
    # Recalage : à t=0 la logistique vaut déjà ~0,09 — on retire ce socle pour
    # qu'un jardin planté hier soit à zéro, et on renormalise sur t=1.
    at_zero = 1.0 / (1.0 + Math.exp(K * C))
    at_one  = 1.0 / (1.0 + Math.exp(-K * (1 - C)))
    ((raw - at_zero) / (at_one - at_zero)).clamp(0.0, 1.0)
  end

  # Rayon de canopée (m) à l'année donnée.
  def canopy_radius_m(year:, maturity_years:, adult_spread_m:)
    (adult_spread_m.to_f / 2.0) * maturity_fraction(year, maturity_years)
  end

  # Couvert d'un patch : 1 − exp(−Σ densité·π·r²). Les densités sont en plants/m²,
  # les rayons en mètres. `specimens` = [{ density:, maturity_years:, spread_m: }].
  def patch_cover(year:, specimens:)
    somme = specimens.sum do |s|
      r = canopy_radius_m(year: year, maturity_years: s[:maturity_years], adult_spread_m: s[:spread_m])
      s[:density].to_f * Math::PI * (r**2)
    end
    return 0.0 if somme <= 0
    (1.0 - Math.exp(-somme)).clamp(0.0, 1.0)
  end

  # Couvert global, pondéré par les surfaces. `patches` = [{ area_m2:, cover: }].
  def global_cover(patches)
    total = patches.sum { |p| p[:area_m2].to_f }
    return 0.0 if total <= 0
    patches.sum { |p| p[:area_m2].to_f * p[:cover].to_f } / total
  end

  # Les quatre états canoniques du couvert (PRD §6.6) — les bornes sont des
  # SEUILS HAUTS exclusifs : « couvert ouvert » tant qu'on est sous 30 %.
  def cover_state(cover)
    percent = cover.to_f * 100
    return "open" if percent < 30
    return "closing" if percent < 65
    return "almost_closed" if percent < 85
    "closed"
  end

  def cover_percent(cover) = (cover.to_f * 100).round
end
