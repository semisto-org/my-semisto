# Administratif (2026-10-21) — l'édition EN LIGNE des listes Dépenses / Recettes,
# « façon Airtable » : UN champ à la fois, depuis la cellule, sans formulaire.
#
#   PATCH /administratio/{expenses|revenues}/:id/champ  (field, value, courante)
#
# Le champ est pris dans une liste blanche par contrôleur (`champs_en_ligne`) ;
# l'écriture passe par `update!`, donc par les mêmes validations, le même
# journal des pièces et le même verrou d'exercice clôturé que la fiche. La
# réponse remplace la seule rangée (turbo_stream) : enregistrée, la cellule le
# dit ; refusée, elle garde la valeur refusée et le message, à sa place.
module Administratio::EditionEnLigne
  extend ActiveSupport::Concern

  def champ
    piece = piece_en_ligne
    field = params[:field].to_s
    return head :unprocessable_entity unless champs_en_ligne.include?(field)

    appliquer_en_ligne(piece, field, params[:value])
    rendre_rangee(piece.reload, enregistre: field)
  rescue ActiveRecord::RecordInvalid => e
    erreur = { field: field, message: message_en_ligne(e.record, field), valeur: params[:value] }
    rendre_rangee(piece.reload, erreur: erreur, status: :unprocessable_entity)
  end

  private

  # L'écriture d'un champ : par défaut un attribut de la pièce. La page TVA y
  # ajoute des champs composés (contrepartie, n° TVA du contact).
  # 2026-11-01 (tableau « façon Airtable ») : les montants et le projet de la
  # ventilation sont des champs composés eux aussi.
  def appliquer_en_ligne(piece, field, brut)
    case field
    when "amount_excl_vat", "total_incl_vat" then appliquer_montant(piece, field, brut)
    when "project_id" then appliquer_projet(piece, brut)
    else piece.update!(field => valeur_en_ligne(field, brut))
    end
  end

  # Le HTVA ou le TTC d'une pièce à UN taux : le montant saisi fait foi (comme
  # au formulaire, `vat_included` dit lequel) et la TVA s'en déduit. Une
  # ventilation unique qui portait tout le HT le suit. Plusieurs taux : les
  # lignes font foi, refusé ici (la cellule est figée).
  def appliquer_montant(piece, field, brut)
    texte = brut.to_s.gsub(/[[:space:]€]/, "")
    unless texte.match?(/\A-?\d+([.,]\d{1,2})?\z/) && !piece.multi_rate?
      cle = piece.multi_rate? ? t("administratio.liste.en_ligne.multi_taux") : t("administratio.liste.en_ligne.montant_invalide")
      piece.errors.add(field.to_sym, cle)
      raise ActiveRecord::RecordInvalid, piece
    end
    ancien_ht = piece.amount_excl_vat_cents
    allocations = piece.allocations.to_a # chargées : l'autosave verra le montant changé
    unique = allocations.size == 1 ? allocations.first : nil
    piece.assign_attributes(vat_included: field == "total_incl_vat", amount_euros: texte)
    piece.valid? # calcule HT / TVA / TTC (`compute_totals`), sans rien écrire
    unique.amount_cents = piece.amount_excl_vat_cents if unique && unique.amount_cents == ancien_ht && piece.amount_excl_vat_cents >= 0
    piece.save!
  end

  # Le projet de la ventilation : UN projet porte tout le HT ; « Aucun projet »
  # retire la ventilation. Plusieurs projets se répartissent depuis la fiche.
  def appliquer_projet(piece, brut)
    allocations = piece.allocations.to_a
    if allocations.size > 1
      piece.errors.add(:project_id, t("administratio.liste.en_ligne.plusieurs_projets"))
      raise ActiveRecord::RecordInvalid, piece
    end
    projet = brut.presence && current_hub.projects.find(brut)
    attributs = if projet.nil? then allocations.map { |a| { id: a.id, _destroy: "1" } }
    elsif allocations.first then [ { id: allocations.first.id, project_id: projet.id } ]
    else [ { project_id: projet.id, amount_cents: [ piece.amount_excl_vat_cents.to_i, 0 ].max } ]
    end
    piece.update!(allocations_attributes: attributs)
  end

  # La rangée rendue et sa cible : celles de la liste par défaut ; la page TVA
  # a les siennes (`tva_pieces/_rangee_*`, `tva_<pièce>`).
  def partial_en_ligne(_piece) = "rangee"
  def cible_en_ligne(piece) = helpers.dom_id(piece, :rangee)
  def flux_en_ligne(_piece) = []

  def valeur_en_ligne(field, brut)
    case field
    when "category" then brut.to_s.strip # colonne NOT NULL, vide = ""
    when "payment_date", "received_at", "invoice_date", "date" then brut.presence && Date.iso8601(brut.to_s)
    when "name" then brut.to_s.strip
    when "pole_id" then brut.presence && current_hub.poles.find(brut).id
    when "pole_ids" then current_hub.poles.where(id: Array(brut).compact_blank).pluck(:id)
    # 2026-11-01 : le client / fournisseur : un contact DU HUB, ou aucun.
    when "contact_id", "supplier_contact_id" then brut.presence && current_hub.contacts.find(brut).id
    else brut
    end
  rescue Date::Error
    piece_en_ligne.errors.add(field.to_sym, :invalid)
    raise ActiveRecord::RecordInvalid, piece_en_ligne
  end

  # Le libellé de la COLONNE (« Statut : … »), pas le nom anglais de l'attribut ;
  # une erreur portée par un autre champ garde son message complet.
  def message_en_ligne(record, field)
    attribut = field == "pole_ids" ? :poles : field.to_sym
    propres = record.errors.messages_for(attribut)
    return record.errors.full_messages.to_sentence if propres.empty?
    "#{t("administratio.liste.en_ligne.champs.#{field}")} : #{propres.to_sentence}"
  end

  def rendre_rangee(piece, status: :ok, **etat)
    flux = [ turbo_stream.replace(cible_en_ligne(piece), partial: partial_en_ligne(piece),
                                  locals: rangee_locals(piece).merge(courante: params[:courante].present?,
                                                                    sans_fournisseur: params[:sans_fournisseur].present?, **etat)) ]
    flux << turbo_stream.update("liste-annonce", t("administratio.liste.en_ligne.enregistre")) if etat[:enregistre]
    flux.concat(flux_en_ligne(piece)) if etat[:enregistre]
    render turbo_stream: flux, status: status
  end
end
