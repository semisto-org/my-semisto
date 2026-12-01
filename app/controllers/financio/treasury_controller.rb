# ISC-1521 → ISC-1523 — la trésorerie : les comptes, la projection à 3 mois
# poste par poste, et les encours.
class Financio::TreasuryController < Financio::BaseController
  def show
    @treasury = Financio::Treasury.new(@scope, freshness: @freshness)
  end
end
