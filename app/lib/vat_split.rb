# Arrondi TVA (2026-10-20) — les deux sens du calcul, en cents, au même endroit.
#
#   • depuis le HT  : TVA = HT × taux, arrondie au cent ; TTC = HT + TVA ;
#   • depuis le TTC : HT = TTC / (1 + taux), arrondi au cent ; TVA = TTC − HT.
#
# Le second sens garde le TTC saisi au cent près. Repasser par le HT ne le garde
# pas : 100,00 € à 21 % → HT 82,64 → TVA 17,35 → TTC 99,99 €.
# `rate` est la valeur stockée sur la pièce ("21", "5.5", "exempt"…) ; les taux
# sans TVA (0, exempt, intracom) donnent TVA 0 et HT = TTC. « non_deductible »
# aussi : la TVA payée n'est pas récupérable, elle fait partie du coût.
module VatSplit
  require "bigdecimal"
  require "bigdecimal/util"

  ZERO_RATES = %w[0 exempt intracom non_deductible].freeze

  module_function

  def zero?(rate) = ZERO_RATES.include?(rate.to_s) || rate.to_s.to_d.zero?

  # TVA (cents) d'un HT (cents).
  def vat_from_net(net_cents, rate)
    return 0 if zero?(rate)
    (net_cents.to_i * rate.to_s.to_d / 100).round
  end

  # [HT, TVA] (cents) d'un TTC (cents) ; HT + TVA == TTC, toujours.
  def from_gross(gross_cents, rate)
    gross = gross_cents.to_i
    return [ gross, 0 ] if zero?(rate)
    net = (gross.to_d / (1 + rate.to_s.to_d / 100)).round
    [ net, gross - net ]
  end
end
