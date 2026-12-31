# Administratif : ce que partagent les pages v1 du Rapprochement, des Mouvements et des formulaires de
# pièces pour rediriger vers l'écran React (`ReactRedirect`). Chaque paramètre qui désigne quelque chose
# du hub (compte, mouvement) est RETROUVÉ dans le hub avant de voyager : un compte ou un mouvement
# d'ailleurs, un texte forgé (tableau, hash) ou une valeur hors liste ne s'emportent pas, jamais une
# adresse qui dirait qu'ils existent.
module Administratio::ToReact
  extend ActiveSupport::Concern

  MONTHS = /\A\d{4}-(0[1-9]|1[0-2])\z/
  VIEWS = %w[ecartes rapproches].freeze

  private

  # Les paramètres de la page v1 du Rapprochement, bornés. Toutes les clés y sont, `nil` quand la valeur
  # est refusée (`redirects_to_react` retire alors le paramètre de la requête).
  def reconciliation_bound(source)
    source = source.respond_to?(:to_unsafe_h) ? source.to_unsafe_h : source.to_h
    source = source.stringify_keys
    view = chaine(source["vue"]).presence_in(VIEWS)
    month = chaine(source["month"]) if chaine(source["month"]).to_s.match?(MONTHS)
    page = chaine(source["page"]).to_i
    {
      q: chaine(source["q"]).to_s.strip.first(200).presence,
      vue: view,
      account: resolved_hub_id(current_hub.cash_accounts, source["account"]),
      direction: chaine(source["direction"]).presence_in(%w[in out]),
      month: month,
      page: (page.to_s if page > 1),
      tx: chosen_transaction(source, view)
    }
  end

  # Le mouvement que la page v1 montrait : `tx`, ou, quand celui-ci vient d'être traité (il a quitté la
  # file), `following`. Les onglets écartés et rapprochés gardent `tx`.
  def chosen_transaction(source, view)
    candidates = [ source["tx"], source["following"] ].filter_map { |value| current_hub.transactions.find_by(id: chaine(value)) }
    return candidates.first&.id&.to_s if view
    (candidates.find { |tx| current_hub.transactions.to_reconcile.exists?(tx.id) } || candidates.first)&.id&.to_s
  end

  # Le Rapprochement d'où l'on vient (`return_to` d'un formulaire de pièce créée depuis un mouvement), en
  # adresse du routeur de l'app : « Annuler » et l'enregistrement y reviennent. Rien d'autre qu'une page du
  # Rapprochement de ce hub : sinon nil, et l'écran retombe sur le Rapprochement nu.
  def reconciliation_react_return
    path = InternalPath.sur(params[:return_to])
    return unless path

    uri = URI.parse(path)
    return unless uri.path == administratio_reconciliation_path

    query = Rack::Utils.parse_nested_query(uri.query.to_s)
    ReactRedirect.rapprochement(reconciliation_bound(query).stringify_keys, base: "/administration/reconciliation")
  rescue URI::InvalidURIError, ArgumentError
    nil
  end

  # Un mouvement de CE hub, à prérécrire dans le formulaire d'une pièce neuve (`from_transaction`, ou
  # `reconcile_transaction_id`) : nil quand il est inconnu ou d'ailleurs.
  def starting_transaction
    id = chaine(params[:from_transaction]).presence || chaine(params[:reconcile_transaction_id]).presence
    id && current_hub.transactions.find_by(id: id)
  end

  def resolved_hub_id(scope, value)
    text = chaine(value)
    text.present? ? scope.find_by(id: text)&.id&.to_s : nil
  end

  # Un paramètre n'est lu que s'il est un texte : jamais un tableau ni un hash forgé.
  def chaine(value) = value.is_a?(String) ? value : nil
end
