# Administratif (2026-10-21) — l'édition EN LIGNE des listes Dépenses / Recettes,
# « façon Airtable » : UN champ à la fois, depuis la cellule, sans formulaire.
#
#   PATCH /administratio/{expenses|revenues}/:id/champ  (field, value, courante)
#
# Le champ est pris dans une liste blanche par contrôleur (`inline_fields`) ;
# l'écriture passe par `update!`, donc par les mêmes validations, le même
# journal des pièces et le même verrou d'exercice clôturé que la fiche. La
# réponse remplace la seule rangée (turbo_stream) : enregistrée, la cellule le
# dit ; refusée, elle garde la valeur refusée et le message, à sa place.
module Administratio::InlineEditing
  extend ActiveSupport::Concern

  def champ
    record = inline_record
    field = params[:field].to_s
    return head :unprocessable_entity unless inline_fields.include?(field)

    apply_online(record, field, params[:value])
    render_row(record.reload, enregistre: field)
  rescue ActiveRecord::RecordInvalid => e
    error = { field: field, message: online_message(e.record, field), valeur: params[:value] }
    render_row(record.reload, erreur: error, status: :unprocessable_entity)
  end

  private

  # L'écriture d'un champ : par défaut un attribut de la pièce. La page TVA y
  # ajoute des champs composés (contrepartie, n° TVA du contact).
  # 2026-11-01 (tableau « façon Airtable ») : les montants et le projet de la
  # ventilation sont des champs composés eux aussi. Le geste lui-même vit dans
  # `Administratio::RecordField`, partagé avec l'écran v2.
  def apply_online(record, field, raw)
    writing = Administratio::RecordField.new(record, hub: current_hub)
    case field
    when *Administratio::RecordField::AMOUNTS then writing.montant!(field, raw)
    when "project_id" then writing.projet!(raw)
    else record.update!(field => inline_value(field, raw))
    end
  end

  # La rangée rendue et sa cible : celles de la liste par défaut ; la page TVA
  # a les siennes (`tva_pieces/_rangee_*`, `tva_<pièce>`).
  def inline_partial(_record) = "rangee"
  def inline_target(record) = helpers.dom_id(record, :rangee)
  def inline_stream(_record) = []

  def inline_value(field, raw) = Administratio::RecordField.new(inline_record, hub: current_hub).valeur(field, raw)

  def online_message(record, field) = Administratio::RecordField.message(record, field)

  def render_row(record, status: :ok, **state)
    stream = [ turbo_stream.replace(inline_target(record), partial: inline_partial(record),
                                  locals: row_locals(record).merge(courante: params[:courante].present?,
                                                                    sans_fournisseur: params[:sans_fournisseur].present?, **state)) ]
    stream << turbo_stream.update("liste-annonce", t("administratio.liste.en_ligne.enregistre")) if state[:enregistre]
    stream.concat(inline_stream(record)) if state[:enregistre]
    render turbo_stream: stream, status: status
  end
end
