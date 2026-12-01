# Le calcul du prix d'une activité Academy (2026-11-04) : l'affichage des montants
# au format de l'écran, le même que celui du JavaScript (`toLocaleString("fr-BE")`).
module PriceEstimatesHelper
  def price_estimate_eur(cents)
    return "" if cents.nil?

    number_to_currency(cents / 100.0, unit: "€", separator: ",", delimiter: " ", format: "%n %u", precision: 2)
  end

  # La part au pot commun d'un bénéfice, au taux de la règle du pôle (0 = hors règle).
  def price_estimate_common_pot_cents(net_cents, rate)
    return 0 unless net_cents&.positive? && rate.to_d.positive?

    (net_cents * rate.to_d / 100).round.to_i
  end

  # Le taux de la règle de contribution qui s'appliquerait à la session, nil hors règle.
  def price_estimate_contribution_rate(project)
    contribution = PoleContribution.for(project, net_cents: 0)
    return nil unless contribution.applicable? && !contribution.experience?

    contribution.rate_percent.to_d.positive? ? contribution.rate_percent : nil
  end

  def price_estimate_unit(kind) = t("price_estimate.units.#{kind}", default: t("price_estimate.units.other"))
end
