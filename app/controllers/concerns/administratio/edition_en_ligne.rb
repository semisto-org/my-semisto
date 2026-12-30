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
    record = piece_en_ligne
    field = params[:field].to_s
    return head :unprocessable_entity unless champs_en_ligne.include?(field)

    appliquer_en_ligne(record, field, params[:value])
    rendre_rangee(record.reload, enregistre: field)
  rescue ActiveRecord::RecordInvalid => e
    error = { field: field, message: message_en_ligne(e.record, field), valeur: params[:value] }
    rendre_rangee(record.reload, erreur: error, status: :unprocessable_entity)
  end

  private

  # L'écriture d'un champ : par défaut un attribut de la pièce. La page TVA y
  # ajoute des champs composés (contrepartie, n° TVA du contact).
  # 2026-11-01 (tableau « façon Airtable ») : les montants et le projet de la
  # ventilation sont des champs composés eux aussi. Le geste lui-même vit dans
  # `Administratio::ChampDePiece`, partagé avec l'écran v2.
  def appliquer_en_ligne(record, field, raw)
    writing = Administratio::ChampDePiece.new(record, hub: current_hub)
    case field
    when *Administratio::ChampDePiece::MONTANTS then writing.montant!(field, raw)
    when "project_id" then writing.projet!(raw)
    else record.update!(field => valeur_en_ligne(field, raw))
    end
  end

  # La rangée rendue et sa cible : celles de la liste par défaut ; la page TVA
  # a les siennes (`tva_pieces/_rangee_*`, `tva_<pièce>`).
  def partial_en_ligne(_record) = "rangee"
  def cible_en_ligne(record) = helpers.dom_id(record, :rangee)
  def flux_en_ligne(_record) = []

  def valeur_en_ligne(field, raw) = Administratio::ChampDePiece.new(piece_en_ligne, hub: current_hub).valeur(field, raw)

  def message_en_ligne(record, field) = Administratio::ChampDePiece.message(record, field)

  def rendre_rangee(record, status: :ok, **state)
    stream = [ turbo_stream.replace(cible_en_ligne(record), partial: partial_en_ligne(record),
                                  locals: rangee_locals(record).merge(courante: params[:courante].present?,
                                                                    sans_fournisseur: params[:sans_fournisseur].present?, **state)) ]
    stream << turbo_stream.update("liste-annonce", t("administratio.liste.en_ligne.enregistre")) if state[:enregistre]
    stream.concat(flux_en_ligne(record)) if state[:enregistre]
    render turbo_stream: stream, status: status
  end
end
