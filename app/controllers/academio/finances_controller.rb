module Academio
  # Bilan financier d'Academio : rentabilité par activité et par type. Lecture pure,
  # hub-scopée. Recettes = inscriptions encaissées + recettes Administratio rattachées ;
  # dépenses = dépenses Administratio rattachées à l'activité.
  class FinancesController < InterfaceController
    self.interface_key = "academio"

    def show
      redirige_vers_react # le bilan est en React (`/app/academy/reporting/finances`)
    end
  end
end
