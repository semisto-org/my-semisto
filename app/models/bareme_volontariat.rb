# Audit comptable (priorité 8) — le BARÈME LÉGAL des défraiements de volontaires
# (loi du 3 juillet 2005 relative aux droits des volontaires) et de l'indemnité
# kilométrique qui leur sert de plafond (fonction publique fédérale, montant
# annuel indexé chaque 1er juillet, AR du 18 janvier 1965).
#
# Ce sont des montants publiés : ils ne se calculent pas, ils se recopient. Chaque
# année, ajouter la ligne de la nouvelle période (sources : Moniteur, circulaires
# du SPF BOSA, levolontariat.be). Une date hors barème rend nil : l'écran le dit
# au lieu d'inventer un plafond.
#
#   • forfait      : plafond par jour et par an, par volontaire, toutes
#                    organisations confondues ; plafond annuel majoré pour les
#                    catégories spéciales (sport, garde de nuit, transport non
#                    urgent de malades) ;
#   • km voiture   : plafond par km des frais réels de déplacement ;
#   • km vélo      : idem à vélo ;
#   • cumul        : forfait et frais réels ne se cumulent pas, SAUF des frais de
#                    déplacement réels jusqu'à 2 000 km par an.
module BaremeVolontariat
  KM_CUMUL_MAX = 2_000

  # [du, au, € par km] — montant annuel de la fonction publique fédérale.
  KM_VOITURE = [
    [ Date.new(2025, 7, 1), Date.new(2026, 6, 30), BigDecimal("0.4449") ],
    [ Date.new(2026, 7, 1), Date.new(2027, 6, 30), BigDecimal("0.4761") ]
  ].freeze

  # année => { jour, an, an majoré (catégories spéciales), vélo € par km }
  FORFAITS = {
    2025 => { jour: BigDecimal("42.31"), an: BigDecimal("1692.51"), an_majore: BigDecimal("3108.44"), velo: nil },
    2026 => { jour: BigDecimal("44.02"), an: BigDecimal("1760.83"), an_majore: BigDecimal("3233.91"), velo: BigDecimal("0.37") }
  }.freeze

  module_function

  # Le plafond voiture en vigueur à cette date (€ par km), ou nil.
  def km_voiture(on = Date.current)
    KM_VOITURE.find { |du, au, _| (du..au).cover?(on) }&.last
  end

  # La période du plafond voiture qui couvre cette date : [du, au], ou nil.
  def km_voiture_periode(on = Date.current)
    KM_VOITURE.find { |du, au, _| (du..au).cover?(on) }&.first(2)
  end

  # Les plafonds forfaitaires de l'année, ou nil si l'année n'est pas au barème.
  def forfait(annee) = FORFAITS[annee.to_i]

  # Un tarif (en cents par km) dépasse-t-il le plafond à cette date ? nil quand
  # la date est hors barème (on ne sait pas).
  def tarif_au_dessus?(rate_cents, on = Date.current)
    plafond = km_voiture(on) or return nil
    BigDecimal(rate_cents.to_i) / 100 > plafond
  end
end
