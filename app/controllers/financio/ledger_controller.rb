# ISC-1524 → ISC-1526, ISC-1528 — « Recettes et dépenses » : totaux et
# comparaison, « pour 100 € », catégories, et les prestations à côté des
# heures, par personne.
class Financio::LedgerController < Financio::BaseController
  def show
    @ledger = Financio::Ledger.new(@scope, period: params[:period])
    @coverage = Financio::Coverage.new(@scope, @ledger.range)
  end
end
