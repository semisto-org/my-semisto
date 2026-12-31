# Administratio — les PIÈCES DU TRIMESTRE, corrigées depuis la page TVA
# (2026-10-21, demande de Michael) : dépenses, recettes et ventes shop du
# trimestre, chaque champ qui pèse sur la déclaration éditable en ligne.
#
#   PATCH /administratio/vat/documents/:kind/:id/field  (kind = expense | revenue)
#
# Même geste que les listes Dépenses / Recettes (`Administratio::InlineEditing`).
# La liste blanche et les deux champs composés (contrepartie, n° TVA) vivent dans
# `Administratio::VatRecordsWriting`, partagé avec l'API de l'écran v2.
# La réponse remplace la rangée, puis la synthèse et les grilles, recalculées.
class Administratio::VatRecordsController < Administratio::BaseController
  include Administratio::InlineEditing
  include Administratio::VatRecordsWriting
  before_action :set_record

  FIELDS = Administratio::VatRecordsWriting::FIELDS

  private

  def set_record
    @kind = params[:kind].to_s
    return head(:not_found) unless FIELDS.key?(@kind)
    @piece = (@kind == "expense" ? current_hub.expenses : current_hub.revenues).find(params[:id])
    @quarter = VatReturn::Quarter.from_key(params[:quarter]) || VatReturn.default_quarter
    @structure = current_hub.structures.find_by(id: params[:structure_id]) || Structure.default_for(current_hub)
  end

  def inline_record = @piece
  def inline_fields = FIELDS.fetch(@kind)

  def inline_partial(record) = record.is_a?(Expense) ? "administratio/tva/rangee_depense" : "administratio/tva/rangee_recette"
  def inline_target(record) = helpers.dom_id(record, :tva)

  def row_locals(record)
    vat = vat_return
    locals = { vat: vat, poles: current_hub.poles.where(enabled: true).order(:position), contexte: contexte }
    record.is_a?(Expense) ? locals.merge(ex: record) : locals.merge(rev: record, shop: vat.shop_revenue?(record))
  end

  # Les chiffres bougent avec la pièce : synthèse, grilles et compteurs des onglets.
  def inline_stream(_record)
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
