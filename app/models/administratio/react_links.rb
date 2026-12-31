# Les adresses des écrans React d'Administratif (`/app/administration/…`), pour les
# liens que l'API donne à l'écran : une pièce, un fournisseur, un mouvement, une
# déclaration de TVA. Un seul endroit, pour qu'aucun lien de l'écran ne mène à une
# page v1 (`/administratio/…`). Les fichiers (PDF, XML, blobs) restent des routes Rails.
module Administratio::ReactLinks
  BASE = "/app/administration".freeze

  def self.to(screen, **params)
    q = params.compact.to_query
    "#{BASE}/#{screen}#{q.empty? ? "" : "?#{q}"}"
  end

  def self.expense(id, **p) = to("expenses", record: id, **p)
  def self.expense_to_edit(id) = expense(id, mode: "edit")
  def self.new_expense(**p) = to("expenses", record: "new", **p)
  def self.revenue(id, **p) = to("revenues", record: id, **p)
  def self.revenue_to_edit(id) = revenue(id, mode: "edit")
  def self.new_revenue(**p) = to("revenues", record: "new", **p)
  def self.transaction(id) = to("transactions", record: id)
  def self.rapprochement(**p) = to("reconciliation", **p)
  def self.vat(quarter:, structure_id: nil) = to("vat", quarter: quarter, structure_id: structure_id)
  def self.new_assembly(structure_id: nil) = to("assemblies", record: "new", structure_id: structure_id)
  def self.fiscal_year(id, structure_id: nil) = to("fiscal-years", record: id, structure_id: structure_id)
  def self.member(id, structure_id: nil) = to("members", record: id, structure_id: structure_id)

  # La contrepartie d'une pièce (fournisseur, client) : le contact du hub, ou le nom tapé.
  def self.supplier(contact_id: nil, name: nil)
    contact_id ? to("suppliers", contact: contact_id) : to("suppliers", name: name.to_s.squish.presence)
  end

  # Le fichier XML du listing annuel des clients (un fichier, rendu par l'API).
  def self.listing_file(year:, structure_id: nil) = "/api/v1/administratio/vat/listing/xml?#{{ structure_id: structure_id, year: year }.compact.to_query}"

  # La fiche d'un contact (annuaire React).
  def self.contact(id) = "/app/contacts/#{id}"

  # La fiche d'une inscription Academy, dans la liste de participants de sa session.
  def self.registration(participant)
    rec = participant.recording
    rec && "/app/projects/#{rec.bucket_id}/participants/#{rec.parent_id}/registrations/#{rec.id}"
  end

  # La pièce rapprochée d'un mouvement, ou la déclaration de TVA qu'il solde.
  def self.reconciled_record(doc)
    case doc
    when ::Expense then expense(doc.id)
    when ::Revenue then revenue(doc.id)
    when ::VatDeclaration then vat(quarter: doc.period.key, structure_id: doc.structure_id)
    end
  end
end
