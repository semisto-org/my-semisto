# Vague DEVIS (réponse 3 de Michael, 2026-08-12) — LE PRIX D'UN PLANT.
#
# « Le prix du lot × un coefficient — précision : 1,5. »
#
# Pourquoi cette règle existe : le relevé de production du 2026-08-11 a montré
# **3 specimens de palette sur 611 portant un prix**, alors que **les 1 386 lots
# de pépinière en portent tous un**. Un devis tiré de la palette sortait donc à
# 0 € — pas « approximatif », NUL. Le prix de vente d'un plant n'est pas une
# donnée à ressaisir : il se dérive de ce que la pépinière annonce.
#
# Trois origines, dans cet ordre, et l'écran les DIT (un prix dont on ne sait
# pas d'où il vient ne se corrige jamais) :
#
#   1. `manual`   — le specimen porte un prix saisi : il gagne, toujours. Le
#                   designer a tranché, on ne recalcule pas derrière lui.
#   2. `nursery`  — le lot disponible le moins cher × le coefficient du hub.
#   3. nil        — ni l'un ni l'autre : la ligne part à 0 € et l'écran le
#                   signale (il le signalait déjà : « prix manquant »).
class QuotePricing
  Price = Data.define(:cents, :origin, :source_cents, :coefficient) do
    def known? = cents.positive?
    def from_nursery? = origin == "nursery"
  end

  UNKNOWN = Price.new(cents: 0, origin: nil, source_cents: nil, coefficient: nil)

  # `availability` : {palette_item_id => NurseryAvailability::Entry}. On le passe
  # plutôt que de le recalculer — l'écran de proposition l'a déjà sous la main.
  def initialize(hub:, availability: {})
    @coefficient = ConceptioSettings.price_coefficient(hub)
    @availability = availability || {}
  end

  attr_reader :coefficient

  def for(item)
    return Price.new(cents: item.unit_price_cents.to_i, origin: "manual",
                     source_cents: nil, coefficient: nil) if item.unit_price_cents.to_i.positive?

    batch_cents = @availability[item.id]&.price_cents
    return UNKNOWN if batch_cents.nil? || batch_cents.to_i <= 0

    # Arrondi au centime : un prix de vente s'affiche, il ne traîne pas de
    # décimales invisibles qui feraient diverger le total de la somme des lignes.
    Price.new(cents: (batch_cents.to_i * @coefficient).round, origin: "nursery",
              source_cents: batch_cents.to_i, coefficient: @coefficient)
  end
end
