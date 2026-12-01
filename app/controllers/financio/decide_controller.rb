# ISC-1542 → ISC-1545 — « Décider ensemble » : les signaux calculés, le
# brouillon « Et si… ? », la question au QG, le seuil de sécurité.
class Financio::DecideController < Financio::BaseController
  def show
    @treasury = Financio::Treasury.new(@scope, freshness: @freshness)
    @signals = Financio::Signals.new(@scope, treasury: @treasury).all
  end
end
