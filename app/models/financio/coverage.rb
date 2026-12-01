# ISC-1513 — UN ÉCRAN QUI VENTILE DIT CE QU'IL NE COUVRE PAS.
#
# Mesuré en prod le 23/09/2026 : 88 % des recettes et 49 % des dépenses de
# l'année n'avaient pas de pôle, 0 € de recette n'était rattaché aux 18
# projets de design. Un graphique « par pôle » dessiné sur ces données
# raconterait une histoire fausse avec aplomb. Ces ratios sont donc calculés à
# la volée, période par période, et affichés À CÔTÉ de chaque ventilation —
# en montant, pas en nombre de pièces : une pièce de 5 € sans pôle ne pèse pas
# comme une de 5 000 €.
module Financio
  class Coverage
    def initialize(scope, range)
      @scope = scope
      @range = range
    end

    def revenues_without_pole_ratio
      ratio(revenues.where(pole_id: nil), revenues)
    end

    def expenses_without_pole_ratio
      ratio(expenses.where.missing(:expense_poles), expenses)
    end

    def expenses_without_category_ratio
      ratio(expenses.where(category: [ nil, "" ]), expenses)
    end

    def revenues_without_category_ratio
      ratio(revenues.where(category: [ nil, "" ]), revenues)
    end

    private

    def revenues = @scope.revenues_in(@range)
    def expenses = @scope.expenses_in(@range)

    # nil quand il n'y a rien du tout : « 0 % sans pôle » sur zéro pièce
    # se lirait comme une couverture parfaite.
    def ratio(part, whole)
      total = whole.sum(:amount_excl_vat_cents)
      return nil unless total.positive?
      part.sum(:amount_excl_vat_cents).to_f / total
    end
  end
end
