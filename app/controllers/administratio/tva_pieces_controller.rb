# Administratio — les PIÈCES DU TRIMESTRE, corrigées depuis la page TVA
# (2026-10-21, demande de Michael) : dépenses, recettes et ventes shop du
# trimestre, chaque champ qui pèse sur la déclaration éditable en ligne.
#
#   PATCH /administratio/vat/documents/:kind/:id/field  (kind = expense | revenue)
#
# Même geste que les listes Dépenses / Recettes (`Administratio::EditionEnLigne`).
# La liste blanche et les deux champs composés (contrepartie, n° TVA) vivent dans
# `Administratio::TvaPiecesEcriture`, partagé avec l'API de l'écran v2.
# La réponse remplace la rangée, puis la synthèse et les grilles, recalculées.
class Administratio::TvaPiecesController < Administratio::BaseController
  include Administratio::EditionEnLigne
  include Administratio::TvaPiecesEcriture
  before_action :set_piece

  CHAMPS = Administratio::TvaPiecesEcriture::CHAMPS

  private

  def set_piece
    @kind = params[:kind].to_s
    return head(:not_found) unless CHAMPS.key?(@kind)
    @piece = (@kind == "expense" ? current_hub.expenses : current_hub.revenues).find(params[:id])
    @quarter = VatReturn::Quarter.from_key(params[:quarter]) || VatReturn.default_quarter
    @structure = current_hub.structures.find_by(id: params[:structure_id]) || Structure.default_for(current_hub)
  end

  def piece_en_ligne = @piece
  def champs_en_ligne = CHAMPS.fetch(@kind)

  def partial_en_ligne(record) = record.is_a?(Expense) ? "administratio/tva/rangee_depense" : "administratio/tva/rangee_recette"
  def cible_en_ligne(record) = helpers.dom_id(record, :tva)

  def rangee_locals(record)
    vat = vat_return
    locals = { vat: vat, poles: current_hub.poles.where(enabled: true).order(:position), contexte: contexte }
    record.is_a?(Expense) ? locals.merge(ex: record) : locals.merge(rev: record, shop: vat.shop_revenue?(record))
  end

  # Les chiffres bougent avec la pièce : synthèse, grilles et compteurs des onglets.
  def flux_en_ligne(_record)
    @vat = nil
    locals = { vat: vat_return, quarter: @quarter, structure: @structure }
    [ turbo_stream.replace("tva-synthese", partial: "administratio/tva/synthese", locals: locals),
      turbo_stream.replace("tva-grilles", partial: "administratio/tva/grilles", locals: locals),
      turbo_stream.replace("tva-pieces-onglets", partial: "administratio/tva/pieces_onglets",
                           locals: locals.merge(onglet: params[:onglet].presence || "depenses", a_corriger: params[:a_corriger] == "1")) ]
  end

  # Le dépôt (dans les grilles re-rendues) ne montre ses gestes qu'aux admins.
  def hub_admin? = current_membership&.admin?
  helper_method :hub_admin?

  def vat_return = @vat ||= VatReturn.new(current_hub, @quarter, structure: @structure)
  def contexte = { quarter: @quarter.key, structure_id: @structure&.id, onglet: params[:onglet].presence, a_corriger: params[:a_corriger].presence }.compact
end
