# L'écriture d'UN champ d'une pièce (dépense, recette) depuis sa cellule, « façon
# Airtable » (2026-10-21). Le même geste sert l'écran v1
# (`Administratio::EditionEnLigne`) et l'écran v2 (`PATCH
# /api/v1/my/administration/expenses/:id/field`) : mêmes validations, même
# journal des pièces, même verrou d'exercice clôturé que la fiche.
#
# Tout refus lève `ActiveRecord::RecordInvalid`, l'erreur portée par le champ.
class Administratio::ChampDePiece
  MONTANTS = %w[amount_excl_vat total_incl_vat].freeze

  def initialize(piece, hub:)
    @piece, @hub = piece, hub
  end

  attr_reader :piece

  def appliquer!(field, brut)
    case field
    when *MONTANTS then montant!(field, brut)
    when "project_id" then projet!(brut)
    when "supplier_contact_id" then fournisseur!(brut)
    else piece.update!(field => valeur(field, brut))
    end
  end

  # Le HTVA ou le TTC d'une pièce à UN taux : le montant saisi fait foi (comme
  # au formulaire, `vat_included` dit lequel) et la TVA s'en déduit. Une
  # ventilation unique qui portait tout le HT le suit. Plusieurs taux : les
  # lignes font foi, refusé ici (la cellule est figée). Les milliers se lisent
  # (« 12.345,67 », « 1 234,56 ») : `MontantSaisi`.
  def montant!(field, brut)
    cents = MontantSaisi.cents(brut)
    if cents.nil? || piece.multi_rate?
      cle = piece.multi_rate? ? "administratio.liste.en_ligne.multi_taux" : "administratio.liste.en_ligne.montant_invalide"
      refuser!(field, I18n.t(cle))
    end
    ancien_ht = piece.amount_excl_vat_cents
    allocations = piece.allocations.to_a # chargées : l'autosave verra le montant changé
    unique = allocations.size == 1 ? allocations.first : nil
    piece.assign_attributes(vat_included: field == "total_incl_vat", amount_euros: BigDecimal(cents) / 100)
    piece.valid? # calcule HT / TVA / TTC (`compute_totals`), sans rien écrire
    unique.amount_cents = piece.amount_excl_vat_cents if unique && unique.amount_cents == ancien_ht && piece.amount_excl_vat_cents >= 0
    piece.save!
  end

  # Le projet de la ventilation : UN projet porte tout le HT ; « Aucun projet »
  # retire la ventilation. Plusieurs projets se répartissent depuis la fiche.
  def projet!(brut)
    allocations = piece.allocations.to_a
    refuser!(:project_id, I18n.t("administratio.liste.en_ligne.plusieurs_projets")) if allocations.size > 1
    projet = brut.presence && @hub.projects.find(brut)
    attributs = if projet.nil? then allocations.map { |a| { id: a.id, _destroy: "1" } }
    elsif allocations.first then [ { id: allocations.first.id, project_id: projet.id } ]
    else [ { project_id: projet.id, amount_cents: [ piece.amount_excl_vat_cents.to_i, 0 ].max } ]
    end
    piece.update!(allocations_attributes: attributs)
  end

  # Le nom affiché du fournisseur (`supplier`) suit le contact choisi, comme sur
  # la page TVA : la liste lit d'abord ce nom.
  def fournisseur!(brut)
    contact = (id = valeur("supplier_contact_id", brut)) && @hub.contacts.find(id)
    piece.update!(supplier_contact: contact, supplier: contact&.display_name.to_s)
  end

  def valeur(field, brut)
    case field
    when "category" then brut.to_s.strip # colonne NOT NULL, vide = ""
    when "payment_date", "received_at", "invoice_date", "date" then brut.presence && Date.iso8601(brut.to_s)
    when "name" then brut.to_s.strip
    when "pole_id" then brut.presence && @hub.poles.find(brut).id
    when "pole_ids" then @hub.poles.where(id: Array(brut).compact_blank).pluck(:id)
    # 2026-11-01 : le client / fournisseur : un contact DU HUB, ou aucun.
    when "contact_id", "supplier_contact_id" then brut.presence && @hub.contacts.find(brut).id
    else brut
    end
  rescue Date::Error
    refuser!(field, :invalid)
  end

  # Le libellé de la COLONNE (« Statut : … »), pas le nom anglais de l'attribut ;
  # une erreur portée par un autre champ garde son message complet.
  def self.message(record, field)
    attribut = field == "pole_ids" ? :poles : field.to_sym
    propres = record.errors.messages_for(attribut)
    return record.errors.full_messages.to_sentence if propres.empty?
    "#{I18n.t("administratio.liste.en_ligne.champs.#{field}")} : #{propres.to_sentence}"
  end

  private

  def refuser!(field, message)
    piece.errors.add(field.to_sym, message)
    raise ActiveRecord::RecordInvalid, piece
  end
end
