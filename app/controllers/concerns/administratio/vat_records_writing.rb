# Administratif — ce que la page TVA écrit sur une pièce du trimestre, un champ
# à la fois (2026-10-21). Partagé par l'écran v1 (`Administratio::VatRecordsController`)
# et l'API de l'écran v2 (`Api::V1::MyAdministrationVatController`) : la même
# liste blanche, et deux champs composés en plus des attributs de la pièce,
#   • `contrepartie` : le fournisseur ou le client, retrouvé parmi les contacts
#     du hub par son nom ; un fournisseur inconnu reste en texte libre, un client
#     inconnu devient une organisation (une recette n'a pas de texte libre) ;
#   • `vat_number` : le n° TVA du contact de la pièce (créé depuis le texte
#     libre du fournisseur s'il n'y a pas encore de contact).
# Le reste passe par `Administratio::InlineEditing` (inclus avant) : `update!`,
# donc les mêmes validations, le même journal et le même verrou d'exercice.
module Administratio::VatRecordsWriting
  extend ActiveSupport::Concern

  FIELDS = {
    "expense" => %w[invoice_date contrepartie vat_number category pole_ids expense_type vat_rate
                    billing_zone supply_nature eu_vat_rate status],
    "revenue" => %w[date contrepartie vat_number category pole_id legal_rubric vat_rate status]
  }.freeze

  private

  def apply_online(record, field, raw)
    case field
    when "contrepartie" then apply_counterpart(record, raw.to_s.squish)
    when "vat_number"   then apply_vat_number(record, raw)
    else super
    end
  end

  def apply_counterpart(record, name)
    contact = name.present? ? named_contact(name) : nil
    if record.is_a?(Expense)
      record.update!(supplier_contact: contact, supplier: contact&.display_name || name)
    else
      contact ||= current_hub.contacts.create!(kind: "organisation", organisation_name: name) if name.present?
      record.update!(contact: contact)
    end
  end

  # Le contact dont le nom affiché est exactement la saisie (casse et espaces mis
  # à part) : organisation d'abord, puis personne.
  def named_contact(name)
    key = name.downcase
    current_hub.contacts.where("LOWER(TRIM(organisation_name)) = ?", key).order(:id).first ||
      current_hub.contacts.where("LOWER(TRIM(CONCAT_WS(' ', first_name, last_name))) = ?", key).order(:id).first
  end

  def apply_vat_number(record, raw)
    number = VatNumber.normalize(raw)
    return refuse(record, "vat_number", :invalid) if number && !VatNumber.valid?(number)
    contact = record.is_a?(Expense) ? record.supplier_contact : record.contact
    if contact.nil? && record.is_a?(Expense) && record.supplier.present?
      contact = current_hub.contacts.create!(kind: "organisation", organisation_name: record.supplier.squish)
      record.update!(supplier_contact: contact)
    end
    return refuse(record, "vat_number", :contrepartie_requise) unless contact
    contact.update!(vat_number: number)
  end

  def refuse(record, field, key)
    record.errors.add(field.to_sym, I18n.t("administratio.tva.pieces.erreurs.#{key}"))
    raise ActiveRecord::RecordInvalid, record
  end
end
