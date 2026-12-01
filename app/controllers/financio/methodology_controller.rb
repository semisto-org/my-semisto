# ISC-1550 — « Comment lire ces chiffres » : les sources et leur fraîcheur
# (lues en base, jamais écrites en dur), les conventions, le lexique.
class Financio::MethodologyController < Financio::BaseController
  def show
    @sources = Financio::Sources.new(@scope).all
    @bridge = Financio::Reconciliation.new(@scope) unless @scope.empty?
  end
end
