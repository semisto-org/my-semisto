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
module VolunteeringScale
  MAX_RUNNING_KM = 2_000

  # [du, au, € par km] — montant annuel de la fonction publique fédérale.
  CAR_KM = [
    [ Date.new(2025, 7, 1), Date.new(2026, 6, 30), BigDecimal("0.4449") ],
    [ Date.new(2026, 7, 1), Date.new(2027, 6, 30), BigDecimal("0.4761") ]
  ].freeze

  # année => { jour, an, an majoré (catégories spéciales), vélo € par km }
  FLAT_RATES = {
    2025 => { day: BigDecimal("42.31"), an: BigDecimal("1692.51"), an_majore: BigDecimal("3108.44"), bike: nil },
    2026 => { day: BigDecimal("44.02"), an: BigDecimal("1760.83"), an_majore: BigDecimal("3233.91"), bike: BigDecimal("0.37") },
    # 2027: day and year published by INAMI (riziv.fgov.be, read on 2027-01-01). The
    # increased yearly cap and the bike rate are not published yet: nil until then.
    2027 => { day: BigDecimal("45.80"), an: BigDecimal("1832.02"), an_majore: nil, bike: nil }
  }.freeze

  module_function

  # Le plafond voiture en vigueur à cette date (€ par km), ou nil.
  def car_km(on = Date.current)
    CAR_KM.find { |du, to, _| (du..to).cover?(on) }&.last
  end

  # La période du plafond voiture qui couvre cette date : [du, au], ou nil.
  def car_km_period(on = Date.current)
    CAR_KM.find { |du, to, _| (du..to).cover?(on) }&.first(2)
  end

  # Les plafonds forfaitaires de l'année, ou nil si l'année n'est pas au barème.
  def flat_rate(year) = FLAT_RATES[year.to_i]

  # The yearly cap in cents that holds for a person. While the increased cap of the
  # special categories is unknown, the ordinary one applies: never an invented figure.
  def yearly_cap_cents(flat_rate, special: false)
    (((flat_rate[:an_majore] if special) || flat_rate[:an]) * 100).to_i
  end

  # Un tarif (en cents par km) dépasse-t-il le plafond à cette date ? nil quand
  # la date est hors barème (on ne sait pas).
  def rate_above?(rate_cents, on = Date.current)
    cap = car_km(on) or return nil
    BigDecimal(rate_cents.to_i) / 100 > cap
  end
end
