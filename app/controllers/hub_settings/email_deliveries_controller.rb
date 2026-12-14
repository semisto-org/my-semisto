module HubSettings
  # « Emails envoyés » (demande de Michael, 2026-10-27) — le journal des emails
  # que l'app a remis (ou tenté de remettre) aux personnes du hub : destinataire,
  # type, date, statut. Jamais le contenu. Pour répondre à « je n'ai jamais reçu
  # mon lien » sans aller fouiller les journaux du serveur.
  #
  # Le périmètre est celui de `EmailDelivery.for_hub` : les adresses des
  # personnes de CE hub (membres, comptes, contacts), rien d'autre.
  class EmailDeliveriesController < BaseController
    def index
      redirige_vers_react
    end
  end
end
