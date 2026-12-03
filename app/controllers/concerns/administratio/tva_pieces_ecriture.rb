# Administratif — ce que la page TVA écrit sur une pièce du trimestre, un champ
# à la fois (2026-10-21). Partagé par l'écran v1 (`Administratio::TvaPiecesController`)
# et l'API de l'écran v2 (`Api::V1::MyAdministratifTvaController`) : la même
# liste blanche, et deux champs composés en plus des attributs de la pièce,
#   • `contrepartie` : le fournisseur ou le client, retrouvé parmi les contacts
#     du hub par son nom ; un fournisseur inconnu reste en texte libre, un client
#     inconnu devient une organisation (une recette n'a pas de texte libre) ;
#   • `vat_number` : le n° TVA du contact de la pièce (créé depuis le texte
#     libre du fournisseur s'il n'y a pas encore de contact).
# Le reste passe par `Administratio::EditionEnLigne` (inclus avant) : `update!`,
# donc les mêmes validations, le même journal et le même verrou d'exercice.
module Administratio::TvaPiecesEcriture
  extend ActiveSupport::Concern

  CHAMPS = {
    "expense" => %w[invoice_date contrepartie vat_number category pole_ids expense_type vat_rate
                    billing_zone supply_nature eu_vat_rate status],
    "revenue" => %w[date contrepartie vat_number category pole_id legal_rubric vat_rate status]
  }.freeze

  private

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
    piece.errors.add(field.to_sym, I18n.t("administratio.tva.pieces.erreurs.#{cle}"))
    raise ActiveRecord::RecordInvalid, piece
  end
end
