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
      return redirige_vers_react
      @q = params[:q].to_s.strip
      @status = params[:status].presence_in(EmailDelivery::STATUSES)
      @sign_in_only = params[:kind] == "sign_in"
      @page = [ params[:page].to_i, 1 ].max

      scope = EmailDelivery.for_hub(current_hub).search(@q)
      scope = scope.where(status: @status) if @status
      scope = scope.sign_in if @sign_in_only

      rows = scope.recent_first.offset((@page - 1) * EmailDelivery::PER_PAGE).limit(EmailDelivery::PER_PAGE + 1).to_a
      @more = rows.size > EmailDelivery::PER_PAGE
      @deliveries = rows.first(EmailDelivery::PER_PAGE)
    end
  end
end
