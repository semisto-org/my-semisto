# L'écriture d'UN champ d'une pièce (dépense, recette) depuis sa cellule, « façon
# Airtable » (2026-10-21). Le même geste sert l'écran v1
# (`Administratio::InlineEditing`) et l'écran v2 (`PATCH
# /api/v1/my/administration/expenses/:id/field`) : mêmes validations, même
# journal des pièces, même verrou d'exercice clôturé que la fiche.
#
# Tout refus lève `ActiveRecord::RecordInvalid`, l'erreur portée par le champ.
class Administratio::RecordField
  AMOUNTS = %w[amount_excl_vat total_incl_vat].freeze

  # `targets`: what the screen's choices stand for (`Administratio::AllocationTargets`).
  def initialize(record, hub:, targets: nil)
    @record, @hub, @targets = record, hub, targets
  end

  attr_reader :record

  def apply_all!(field, raw)
    case field
    when *AMOUNTS then amount!(field, raw)
    when "project_id" then project!(raw)
    when "supplier_contact_id" then supplier!(raw)
    else record.update!(field => value(field, raw))
    end
  end

  # Le HTVA ou le TTC d'une pièce à UN taux : le montant saisi fait foi (comme
  # au formulaire, `vat_included` dit lequel) et la TVA s'en déduit. Une
  # ventilation unique qui portait tout le HT le suit. Plusieurs taux : les
  # lignes font foi, refusé ici (la cellule est figée). Les milliers se lisent
  # (« 12.345,67 », « 1 234,56 ») : `EnteredAmount`.
  def amount!(field, raw)
    cents = EnteredAmount.cents(raw)
    if cents.nil? || record.multi_rate?
      key = record.multi_rate? ? "administratio.liste.en_ligne.multi_taux" : "administratio.liste.en_ligne.montant_invalide"
      refuse!(field, I18n.t(key))
    end
    former_ht = record.amount_excl_vat_cents
    allocations = record.allocations.to_a # chargées : l'autosave verra le montant changé
    unique = allocations.size == 1 ? allocations.first : nil
    record.assign_attributes(vat_included: field == "total_incl_vat", amount_euros: BigDecimal(cents) / 100)
    record.valid? # calcule HT / TVA / TTC (`compute_totals`), sans rien écrire
    unique.amount_cents = record.amount_excl_vat_cents if unique && unique.amount_cents == former_ht && record.amount_excl_vat_cents >= 0
    record.save!
  end

  # Le projet de la ventilation : UN projet porte tout le HT ; « Aucun projet »
  # retire la ventilation. Plusieurs projets se répartissent depuis la fiche.
  def project!(raw)
    allocations = record.allocations.to_a
    refuse!(:project_id, I18n.t("administratio.liste.en_ligne.plusieurs_projets")) if allocations.size > 1
    project = raw.presence && (@targets ? @targets.project(raw) : @hub.projects.find(raw))
    attributes = if project.nil? then allocations.map { |a| { id: a.id, _destroy: "1" } }
    elsif allocations.first then [ { id: allocations.first.id, project: project } ]
    else [ { project: project, amount_cents: [ record.amount_excl_vat_cents.to_i, 0 ].max } ]
    end
    record.update!(allocations_attributes: attributes)
  end

  # Le nom affiché du fournisseur (`supplier`) suit le contact choisi, comme sur
  # la page TVA : la liste lit d'abord ce nom.
  def supplier!(raw)
    contact = (id = value("supplier_contact_id", raw)) && @hub.contacts.find(id)
    record.update!(supplier_contact: contact, supplier: contact&.display_name.to_s)
  end

  def value(field, raw)
    case field
    when "category" then raw.to_s.strip # colonne NOT NULL, vide = ""
    when "payment_date", "received_at", "invoice_date", "date" then raw.presence && Date.iso8601(raw.to_s)
    when "name" then raw.to_s.strip
    when "pole_id" then raw.presence && @hub.poles.find(raw).id
    when "pole_ids" then @hub.poles.where(id: Array(raw).compact_blank).pluck(:id)
    # 2026-11-01 : le client / fournisseur : un contact DU HUB, ou aucun.
    when "contact_id", "supplier_contact_id" then raw.presence && @hub.contacts.find(raw).id
    else raw
    end
  rescue Date::Error
    refuse!(field, :invalid)
  end

  # Le libellé de la COLONNE (« Statut : … »), pas le nom anglais de l'attribut ;
  # une erreur portée par un autre champ garde son message complet.
  def self.message(record, field)
    attribute = field == "pole_ids" ? :poles : field.to_sym
    own = record.errors.messages_for(attribute)
    return record.errors.full_messages.to_sentence if own.empty?
    "#{I18n.t("administratio.liste.en_ligne.champs.#{field}")} : #{own.to_sentence}"
  end

  private

  def refuse!(field, message)
    record.errors.add(field.to_sym, message)
    raise ActiveRecord::RecordInvalid, record
  end
end
