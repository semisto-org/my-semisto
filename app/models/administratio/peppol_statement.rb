# « Récupérer les factures Peppol » (2026-10-21) : relève tout de suite la
# boîte Recommand de la structure par défaut du hub (le job le fait chaque
# heure). Commun à l'écran v1 (`Administratio::PeppolInvoicesController`) et
# à l'API de l'écran v2 (`/my/administration/peppol/fetch`).
#
# Le résultat dit l'un de trois états :
#   :releve        la boîte a été lue ; `fetched` factures nouvelles, `errors` illisibles ;
#   :non_configure Recommand n'est pas configuré sur ce serveur (ou la structure n'a pas d'identifiant) ;
#   :injoignable   Recommand ne répond pas : rien n'est cassé, le job réessaiera.
class Administratio::PeppolStatement
  NETWORK_ERRORS = [ RecommandClient::Error, SocketError, Timeout::Error, IOError, SystemCallError,
                     Net::OpenTimeout, Net::ReadTimeout, OpenSSL::SSL::SSLError ].freeze

  Outcome = Data.define(:state, :fetched, :errors) do
    def statement? = state == :releve

    # Le message de l'écran, comme le flash v1.
    def message
      key = "flash.administratio_peppol_invoices"
      case state
      when :non_configure then I18n.t("#{key}.non_configure")
      when :injoignable then I18n.t("#{key}.recommand_injoignable")
      else
        text = I18n.t("#{key}.recommand_recuperees", count: fetched)
        text += " #{I18n.t("#{key}.erreurs", count: errors)}" if errors.positive?
        text
      end
    end
  end

  def self.call(hub) = new(hub).call

  def initialize(hub)
    @hub = hub
  end

  def call
    return result(:non_configure) unless RecommandConfig.configured?

    company_id = SalesInvoiceDelivery.company_id_for(Structure.default_for(@hub))
    return result(:non_configure) if company_id.blank?

    report = RecommandInbox.sync!(hub: @hub, client: RecommandClient.from_config(company_id: company_id))
    Outcome.new(state: :releve, fetched: report.staged.size, errors: report.errors.size)
  rescue *NETWORK_ERRORS => e
    Rails.logger.warn("[recommand] boîte de réception illisible : #{e.class} #{e.message}")
    result(:injoignable)
  end

  private

  def result(state) = Outcome.new(state: state, fetched: 0, errors: 0)
end
