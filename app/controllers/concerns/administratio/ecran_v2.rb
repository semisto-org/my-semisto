# v2 : ce que partagent les écrans React d'Administratif (Accueil, Dépenses,
# Recettes) côté API : la structure et l'exercice regardés (retenus comme en
# v1), la coquille de l'écran, les notes saisies en texte, et le refus d'une
# pièce (`fiscal_year_closed` ou `invalid`, avec le champ fautif).
#
# Inclus dans les contrôleurs `Api::V1::MyAdministratif*`, qui héritent
# d'`Api::V1::Administratio::BaseController` (son `VERROUS_EXERCICE`).
module Administratio::EcranV2
  extend ActiveSupport::Concern

  private

  # La coquille (barre, structures, exercices) d'un écran de la lentille.
  def cadre(structure, year)
    ::Administratio::AccueilVue.new(hub: current_hub, user: Current.user, structure: structure, annee: year).cadre
  end

  # Les notes se saisissent en texte simple dans le tiroir : un paragraphe
  # par bloc, les retours à la ligne gardés.
  def texte_en_html(text)
    text.to_s.strip.split(/\n{2,}/).map { |block| "<p>#{ERB::Util.html_escape(block).gsub("\n", "<br>")}</p>" }.join
  end

  # Les notes d'une pièce : `notes_html` (l'éditeur riche de l'écran) l'emporte sur
  # `notes` (texte simple, d'un client d'API). Le HTML passe par la règle des corps
  # riches (`CorpsRicheAvecPieces.resoudre` : balises assainies, pièces d'un autre hub
  # retirées, celles déjà jointes à `record` gardées). Une pièce déjà enregistrée dont
  # les notes ne sont pas relisibles par l'éditeur refuse l'écrasement depuis l'écran
  # (422 `notes_not_editable`, comme les autres corps riches).
  def notes_en_html!(attrs, record = nil)
    html = attrs.delete("notes_html")
    exiger_corps_relisible!("notes_not_editable", "notes", html || attrs.key?("notes"), record.notes) if record&.persisted?
    if html
      attrs["notes"] = ::CorpsRicheAvecPieces.resoudre(html.to_s, user: Current.user, hub: current_hub,
                                                       existants: ::CorpsRicheAvecPieces.sgids_de(record&.notes))
    elsif attrs.key?("notes")
      attrs["notes"] = texte_en_html(attrs["notes"])
    end
  end

  # 422 : `fiscal_year_closed` pour une pièce d'un exercice clôturé, sinon
  # `invalid` ; les messages, et pour une cellule le champ et son message.
  def refus_piece(record, field: nil)
    lock = (record.errors.details[:base].map { |d| d[:error] } & self.class::VERROUS_EXERCICE).any?
    code = lock ? "fiscal_year_closed" : "invalid"
    messages = field ? [ ::Administratio::ChampDePiece.message(record, field) ] : record.errors.full_messages
    render_error(code, :unprocessable_content, messages: messages, field: field, champs: record.errors.to_hash.transform_keys(&:to_s))
  end

  # `from_transaction` d'un formulaire de pièce neuve : le mouvement du hub à
  # prérécrire (un mouvement d'ailleurs ou inconnu est ignoré en silence), refusé
  # sous un code nommé quand l'écran ne le rapprocherait pas (déjà rapproché,
  # écarté, né d'une pièce en espèces, ou de mauvais sens : `sens` est « out »
  # pour une dépense, « in » pour une recette). Rend `[mouvement, refuse]` :
  # `refuse` vaut true quand la réponse 422 est déjà rendue.
  def mouvement_a_preremplir(direction)
    return [ nil, false ] if params[:from_transaction].blank?
    transaction = current_hub.transactions.find_by(id: params[:from_transaction])
    return [ nil, false ] unless transaction
    code =
      if transaction.cash_generated? then "cash_piece_movement"
      elsif transaction.reconciled? then "movement_reconciled"
      elsif transaction.status == "ignored" then "movement_ignored"
      elsif transaction.direction != direction then "direction_mismatch"
      end
    return [ transaction, false ] unless code
    render_error(code, :unprocessable_content)
    [ nil, true ]
  end

  # `structure_id` d'un AUTRE hub ne sélectionne rien (ISC-204) : « toutes ».
  def structure_demandee
    current_hub.structures.find_by(id: params[:structure_id]) if params[:structure_id].present?
  end

  # L'exercice : `exercice` (une année, ou « all ») quand il est passé, sinon
  # celui que l'écran v1 retient en session pour ce hub, sinon l'année en
  # cours. Un choix fait ici est retenu de même (cookie de session), pour que
  # v1 et v2 restent sur le même exercice.
  def exercice_demande
    memory = request.session[::Administratio::Exercice::SESSION]
    memory = memory.is_a?(Hash) ? memory[current_hub.id.to_s] : nil
    choice = params[:fiscal_year].presence
    if choice && (choice == ::Administratio::Exercice::TOUS || annee_valide(choice))
      retenir(choice) if @current_api_token.is_a?(SessionApiToken)
      memory = choice
    end
    return nil if [ ::Administratio::Exercice::TOUS, ::Administratio::Exercice::FORMER_TOUS ].include?(memory)
    annee_valide(memory) || Date.current.year
  end

  def retenir(choice)
    memory = request.session[::Administratio::Exercice::SESSION]
    memory = memory.is_a?(Hash) ? memory.dup : {}
    memory[current_hub.id.to_s] = choice.to_s
    request.session[::Administratio::Exercice::SESSION] = memory
  end

  def annee_valide(value)
    a = value.to_s.to_i
    a if a.between?(2000, 2100)
  end
end
