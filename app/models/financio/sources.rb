# ISC-1550 — D'OÙ VIENNENT LES CHIFFRES, et de quand ils datent.
#
# Chaque date est LUE EN BASE à l'affichage. La maquette les écrivait en dur ;
# un écran « Méthode » qui affirme « Billit : toutes les heures » alors que la
# synchronisation est tombée depuis trois semaines serait le pire mensonge de
# la lentille, puisque c'est celui qui dit qu'il n'y en a pas.
module Financio
  class Sources
    Source = Struct.new(:key, :last_on, keyword_init: true)

    def initialize(scope)
      @scope = scope
    end

    def all
      [
        Source.new(key: :bank, last_on: Freshness.new(@scope).last_bank_movement_on),
        Source.new(key: :billit, last_on: last_billit),
        Source.new(key: :online, last_on: last_online),
        Source.new(key: :cash, last_on: last_movement(@scope.cash_accounts.where(kind: "cash"))),
        Source.new(key: :timesheets, last_on: @scope.timesheets.maximum(:worked_on))
      ]
    end

    private

    def last_movement(accounts)
      Transaction.where(cash_account_id: accounts.select(:id)).maximum(:date)
    end

    # Les paiements en ligne : les comptes bancaires SANS IBAN (Stripe…), qui
    # se remplissent d'eux-mêmes.
    def last_online
      last_movement(@scope.cash_accounts.where(kind: "bank").where(iban: [ nil, "" ]))
    end

    def last_billit
      [ @scope.all_revenues.where.not(billit_order_id: nil).maximum(:updated_at),
        @scope.all_expenses.where.not(billit_order_id: nil).maximum(:updated_at) ].compact.max&.to_date
    end
  end
end
