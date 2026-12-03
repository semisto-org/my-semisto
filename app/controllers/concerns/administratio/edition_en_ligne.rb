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
  # ventilation sont des champs composés eux aussi. Le geste lui-même vit dans
  # `Administratio::ChampDePiece`, partagé avec l'écran v2.
  def appliquer_en_ligne(piece, field, brut)
    ecriture = Administratio::ChampDePiece.new(piece, hub: current_hub)
    case field
    when *Administratio::ChampDePiece::MONTANTS then ecriture.montant!(field, brut)
    when "project_id" then ecriture.projet!(brut)
    else piece.update!(field => valeur_en_ligne(field, brut))
    end
  end

  # La rangée rendue et sa cible : celles de la liste par défaut ; la page TVA
  # a les siennes (`tva_pieces/_rangee_*`, `tva_<pièce>`).
  def partial_en_ligne(_piece) = "rangee"
  def cible_en_ligne(piece) = helpers.dom_id(piece, :rangee)
  def flux_en_ligne(_piece) = []

  def valeur_en_ligne(field, brut) = Administratio::ChampDePiece.new(piece_en_ligne, hub: current_hub).valeur(field, brut)

  def message_en_ligne(record, field) = Administratio::ChampDePiece.message(record, field)

  def rendre_rangee(piece, status: :ok, **etat)
    flux = [ turbo_stream.replace(cible_en_ligne(piece), partial: partial_en_ligne(piece),
                                  locals: rangee_locals(piece).merge(courante: params[:courante].present?,
                                                                    sans_fournisseur: params[:sans_fournisseur].present?, **etat)) ]
    flux << turbo_stream.update("liste-annonce", t("administratio.liste.en_ligne.enregistre")) if etat[:enregistre]
    flux.concat(flux_en_ligne(piece)) if etat[:enregistre]
    render turbo_stream: flux, status: status
  end
end
