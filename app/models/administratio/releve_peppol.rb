# « Récupérer les factures Peppol » (2026-10-21) : relève tout de suite la
# boîte Recommand de la structure par défaut du hub (le job le fait chaque
# heure). Commun à l'écran v1 (`Administratio::PeppolInvoicesController`) et
# à l'API de l'écran v2 (`/my/administratif/peppol/relever`).
#
# Le résultat dit l'un de trois états :
#   :releve        la boîte a été lue ; `recuperees` factures nouvelles, `erreurs` illisibles ;
#   :non_configure Recommand n'est pas configuré sur ce serveur (ou la structure n'a pas d'identifiant) ;
#   :injoignable   Recommand ne répond pas : rien n'est cassé, le job réessaiera.
class Administratio::RelevePeppol
  ERREURS_RESEAU = [ RecommandClient::Error, SocketError, Timeout::Error, IOError, SystemCallError,
                     Net::OpenTimeout, Net::ReadTimeout, OpenSSL::SSL::SSLError ].freeze

  Resultat = Data.define(:etat, :recuperees, :erreurs) do
    def releve? = etat == :releve

    # Le message de l'écran, comme le flash v1.
    def message
      cle = "flash.administratio_peppol_invoices"
      case etat
      when :non_configure then I18n.t("#{cle}.non_configure")
      when :injoignable then I18n.t("#{cle}.recommand_injoignable")
      else
        texte = I18n.t("#{cle}.recommand_recuperees", count: recuperees)
        texte += " #{I18n.t("#{cle}.erreurs", count: erreurs)}" if erreurs.positive?
        texte
      end
    end
  end

  def self.call(hub) = new(hub).call

  def initialize(hub)
    @hub = hub
  end

  def call
    return resultat(:non_configure) unless RecommandConfig.configured?

    company_id = SalesInvoiceDelivery.company_id_for(Structure.default_for(@hub))
    return resultat(:non_configure) if company_id.blank?

    report = RecommandInbox.sync!(hub: @hub, client: RecommandClient.from_config(company_id: company_id))
    Resultat.new(etat: :releve, recuperees: report.staged.size, erreurs: report.errors.size)
  rescue *ERREURS_RESEAU => e
    Rails.logger.warn("[recommand] boîte de réception illisible : #{e.class} #{e.message}")
    resultat(:injoignable)
  end

  private

  def resultat(etat) = Resultat.new(etat: etat, recuperees: 0, erreurs: 0)
end
