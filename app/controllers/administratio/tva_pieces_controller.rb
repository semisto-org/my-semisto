# Administratio — les PIÈCES DU TRIMESTRE, corrigées depuis la page TVA
# (2026-10-21, demande de Michael) : dépenses, recettes et ventes shop du
# trimestre, chaque champ qui pèse sur la déclaration éditable en ligne.
#
#   PATCH /administratio/vat/documents/:kind/:id/field  (kind = expense | revenue)
#
# Même geste que les listes Dépenses / Recettes (`Administratio::EditionEnLigne`) :
# un champ d'une liste blanche, écrit par `update!` (validations, journal, verrou
# d'exercice). En plus des attributs de la pièce, deux champs composés :
#   • `contrepartie` — le fournisseur ou le client, retrouvé parmi les contacts
#     du hub par son nom ; un fournisseur inconnu reste en texte libre, un client
#     inconnu devient une organisation (une recette n'a pas de texte libre) ;
#   • `vat_number` — le n° TVA du contact de la pièce (créé depuis le texte
#     libre du fournisseur s'il n'y a pas encore de contact).
# La réponse remplace la rangée, puis la synthèse et les grilles, recalculées.
class Administratio::TvaPiecesController < Administratio::BaseController
  include Administratio::EditionEnLigne
  before_action :set_piece

  CHAMPS = {
    "expense" => %w[invoice_date contrepartie vat_number category pole_ids expense_type vat_rate
                    billing_zone supply_nature eu_vat_rate status],
    "revenue" => %w[date contrepartie vat_number category pole_id legal_rubric vat_rate status]
  }.freeze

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

  def partial_en_ligne(piece) = piece.is_a?(Expense) ? "administratio/tva/rangee_depense" : "administratio/tva/rangee_recette"
  def cible_en_ligne(piece) = helpers.dom_id(piece, :tva)

  def rangee_locals(piece)
    vat = vat_return
    locals = { vat: vat, poles: current_hub.poles.where(enabled: true).order(:position), contexte: contexte }
    piece.is_a?(Expense) ? locals.merge(ex: piece) : locals.merge(rev: piece, shop: vat.shop_revenue?(piece))
  end

  # Les chiffres bougent avec la pièce : synthèse, grilles et compteurs des onglets.
  def flux_en_ligne(_piece)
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

  def appliquer_en_ligne(piece, field, brut)
    case field
    when "contrepartie" then appliquer_contrepartie(piece, brut.to_s.squish)
    when "vat_number"   then appliquer_numero_tva(piece, brut)
    else super
    end
  end

  def appliquer_contrepartie(piece, nom)
    contact = nom.present? ? contact_nomme(nom) : nil
    if piece.is_a?(Expense)
      piece.update!(supplier_contact: contact, supplier: contact&.display_name || nom)
    else
      contact ||= current_hub.contacts.create!(kind: "organisation", organisation_name: nom) if nom.present?
      piece.update!(contact: contact)
    end
  end

  # Le contact dont le nom affiché est exactement la saisie (casse et espaces mis
  # à part) : organisation d'abord, puis personne.
  def contact_nomme(nom)
    cle = nom.downcase
    current_hub.contacts.where("LOWER(TRIM(organisation_name)) = ?", cle).order(:id).first ||
      current_hub.contacts.where("LOWER(TRIM(CONCAT_WS(' ', first_name, last_name))) = ?", cle).order(:id).first
  end

  def appliquer_numero_tva(piece, brut)
    numero = NumeroTva.normalize(brut)
    return refuser(piece, "vat_number", :invalid) if numero && !NumeroTva.valid?(numero)
    contact = piece.is_a?(Expense) ? piece.supplier_contact : piece.contact
    if contact.nil? && piece.is_a?(Expense) && piece.supplier.present?
      contact = current_hub.contacts.create!(kind: "organisation", organisation_name: piece.supplier.squish)
      piece.update!(supplier_contact: contact)
    end
    return refuser(piece, "vat_number", :contrepartie_requise) unless contact
    contact.update!(vat_number: numero)
  end

  def refuser(piece, field, cle)
    piece.errors.add(field.to_sym, t("administratio.tva.pieces.erreurs.#{cle}"))
    raise ActiveRecord::RecordInvalid, piece
  end
end
