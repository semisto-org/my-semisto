# Administratif : ce que partagent les pages v1 du Rapprochement, des Mouvements et des formulaires de
# pièces pour rediriger vers l'écran React (`RedirectionReact`). Chaque paramètre qui désigne quelque chose
# du hub (compte, mouvement) est RETROUVÉ dans le hub avant de voyager : un compte ou un mouvement
# d'ailleurs, un texte forgé (tableau, hash) ou une valeur hors liste ne s'emportent pas, jamais une
# adresse qui dirait qu'ils existent.
module Administratio::VersReact
  extend ActiveSupport::Concern

  MOIS = /\A\d{4}-(0[1-9]|1[0-2])\z/
  VUES = %w[ecartes rapproches].freeze

  private

  # Les paramètres de la page v1 du Rapprochement, bornés. Toutes les clés y sont, `nil` quand la valeur
  # est refusée (`redirige_vers_react` retire alors le paramètre de la requête).
  def rapprochement_borne(source)
    source = source.respond_to?(:to_unsafe_h) ? source.to_unsafe_h : source.to_h
    source = source.stringify_keys
    vue = chaine(source["vue"]).presence_in(VUES)
    mois = chaine(source["month"]) if chaine(source["month"]).to_s.match?(MOIS)
    page = chaine(source["page"]).to_i
    {
      q: chaine(source["q"]).to_s.strip.first(200).presence,
      vue: vue,
      account: id_du_hub(current_hub.cash_accounts, source["account"]),
      direction: chaine(source["direction"]).presence_in(%w[in out]),
      month: mois,
      page: (page.to_s if page > 1),
      tx: mouvement_choisi(source, vue)
    }
  end

  # Le mouvement que la page v1 montrait : `tx`, ou, quand celui-ci vient d'être traité (il a quitté la
  # file), `suivant`. Les onglets écartés et rapprochés gardent `tx`.
  def mouvement_choisi(source, vue)
    candidats = [ source["tx"], source["suivant"] ].filter_map { |valeur| current_hub.transactions.find_by(id: chaine(valeur)) }
    return candidats.first&.id&.to_s if vue
    (candidats.find { |tx| current_hub.transactions.to_reconcile.exists?(tx.id) } || candidats.first)&.id&.to_s
  end

  # Le Rapprochement d'où l'on vient (`return_to` d'un formulaire de pièce créée depuis un mouvement), en
  # adresse du routeur de l'app : « Annuler » et l'enregistrement y reviennent. Rien d'autre qu'une page du
  # Rapprochement de ce hub : sinon nil, et l'écran retombe sur le Rapprochement nu.
  def retour_react_du_rapprochement
    chemin = CheminInterne.sur(params[:return_to])
    return unless chemin

    uri = URI.parse(chemin)
    return unless uri.path == administratio_reconciliation_path

    requete = Rack::Utils.parse_nested_query(uri.query.to_s)
    RedirectionReact.rapprochement(rapprochement_borne(requete).stringify_keys, base: "/administration/reconciliation")
  rescue URI::InvalidURIError, ArgumentError
    nil
  end

  # Un mouvement de CE hub, à prérécrire dans le formulaire d'une pièce neuve (`from_transaction`, ou
  # `reconcile_transaction_id`) : nil quand il est inconnu ou d'ailleurs.
  def mouvement_de_depart
    id = chaine(params[:from_transaction]).presence || chaine(params[:reconcile_transaction_id]).presence
    id && current_hub.transactions.find_by(id: id)
  end

  def id_du_hub(scope, valeur)
    texte = chaine(valeur)
    texte.present? ? scope.find_by(id: texte)&.id&.to_s : nil
  end

  # Un paramètre n'est lu que s'il est un texte : jamais un tableau ni un hash forgé.
  def chaine(valeur) = valeur.is_a?(String) ? valeur : nil
end
