# ISC-1516 → ISC-1520 — « En bref » : l'accueil de la lentille. Une phrase
# d'état, quatre chiffres, la trésorerie sur 12 + 3 mois, ce qui a bougé, et
# ce qui permet de s'y fier.
class Financio::HomeController < Financio::BaseController
  def show
    @treasury = Financio::Treasury.new(@scope, freshness: @freshness)
    @overview = Financio::Overview.new(@scope)
  end
end
