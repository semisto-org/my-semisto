# ISC-1529 → ISC-1531 — « Qui fait vivre quoi » : la cascade des
# contributions, une carte par pôle, les frais communs.
class Financio::PolesController < Financio::BaseController
  def show
    @ledger = Financio::Ledger.new(@scope, period: params[:period])
    @poles = Financio::Poles.new(@scope, range: @ledger.range)
    # 2026-10-07 — les pots, nourris par les clôtures de bilan de la période.
    @pots = ContributionPots.new(@scope.hub, range: @ledger.range)
  end
end
