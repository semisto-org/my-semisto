# ISC-1527 — les pièces, en lecture, avec les noms (transparence totale
# décidée le 2026-09-23). Aucun formulaire, aucun lien d'édition : la
# correction d'une pièce passe par Administratif, avec ses droits propres.
class Financio::PiecesController < Financio::BaseController
  PER_PAGE = 30
  KINDS = %w[expenses revenues].freeze

  def index
    @ledger = Financio::Ledger.new(@scope, period: params[:period])
    @kind = KINDS.include?(params[:kind]) ? params[:kind] : "expenses"
    scope = @kind == "revenues" ? @ledger.revenue_pieces : @ledger.expense_pieces
    scope = scope.where(category: params[:category].presence) if params[:category].present? && params[:category] != "none"
    scope = scope.where(category: [ nil, "" ]) if params[:category] == "none"
    scope = scope.where.missing(:expense_poles) if @kind == "expenses" && params[:common] == "1"
    # « D'où vient ce chiffre ? » (2026-10-26) — les pièces d'un pôle, ouvertes
    # depuis le détail d'une carte de l'écran Pôles. `pole=none` : les recettes
    # sans pôle (le « hors pôle » de la cascade).
    @pole = current_hub.poles.find_by(id: params[:pole]) if params[:pole].present? && params[:pole] != "none"
    if @pole
      scope = @kind == "revenues" ? scope.where(pole_id: @pole.id) : scope.where(id: ExpensePole.where(pole_id: @pole.id).select(:expense_id))
    elsif params[:pole] == "none" && @kind == "revenues"
      scope = scope.where(pole_id: nil)
    end
    @total_count = scope.count
    @total_cents = scope.sum(:amount_excl_vat_cents)
    @pages = [ (@total_count.to_f / PER_PAGE).ceil, 1 ].max
    @page = params[:page].to_i.clamp(1, @pages)
    @pieces = scope.limit(PER_PAGE).offset((@page - 1) * PER_PAGE)
  end
end
