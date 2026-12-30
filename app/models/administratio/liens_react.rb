# Les adresses des écrans React d'Administratif (`/app/administration/…`), pour les
# liens que l'API donne à l'écran : une pièce, un fournisseur, un mouvement, une
# déclaration de TVA. Un seul endroit, pour qu'aucun lien de l'écran ne mène à une
# page v1 (`/administratio/…`). Les fichiers (PDF, XML, blobs) restent des routes Rails.
module Administratio::LiensReact
  BASE = "/app/administration".freeze

  def self.vers(ecran, **params)
    q = params.compact.to_query
    "#{BASE}/#{ecran}#{q.empty? ? "" : "?#{q}"}"
  end

  def self.depense(id, **p) = vers("expenses", piece: id, **p)
  def self.depense_a_modifier(id) = depense(id, mode: "modifier")
  def self.depense_neuve(**p) = vers("expenses", piece: "nouvelle", **p)
  def self.recette(id, **p) = vers("revenues", piece: id, **p)
  def self.recette_a_modifier(id) = recette(id, mode: "modifier")
  def self.recette_neuve(**p) = vers("revenues", piece: "nouvelle", **p)
  def self.mouvement(id) = vers("transactions", piece: id)
  def self.rapprochement(**p) = vers("reconciliation", **p)
  def self.tva(quarter:, structure_id: nil) = vers("vat", quarter: quarter, structure_id: structure_id)
  def self.assemblee_neuve(structure_id: nil) = vers("assemblies", piece: "nouvelle", structure_id: structure_id)
  def self.exercice(id, structure_id: nil) = vers("fiscal-years", fiche: id, structure_id: structure_id)
  def self.membre(id, structure_id: nil) = vers("members", piece: id, structure_id: structure_id)

  # La contrepartie d'une pièce (fournisseur, client) : le contact du hub, ou le nom tapé.
  def self.fournisseur(contact_id: nil, nom: nil)
    contact_id ? vers("suppliers", contact: contact_id) : vers("suppliers", nom: nom.to_s.squish.presence)
  end

  # Le fichier XML du listing annuel des clients (un fichier, rendu par l'API).
  def self.fichier_listing(year:, structure_id: nil) = "/api/v1/administratio/vat/listing/xml?#{{ structure_id: structure_id, year: year }.compact.to_query}"

  # La fiche d'un contact (annuaire React).
  def self.contact(id) = "/app/contacts/#{id}"

  # La fiche d'une inscription Academy, dans la liste de participants de sa session.
  def self.inscription(participant)
    rec = participant.recording
    rec && "/app/projects/#{rec.bucket_id}/participants/#{rec.parent_id}/registrations/#{rec.id}"
  end

  # La pièce rapprochée d'un mouvement, ou la déclaration de TVA qu'il solde.
  def self.piece_rapprochee(doc)
    case doc
    when ::Expense then depense(doc.id)
    when ::Revenue then recette(doc.id)
    when ::VatDeclaration then tva(quarter: doc.period.key, structure_id: doc.structure_id)
    end
  end
end
