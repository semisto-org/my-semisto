# 2026-10-27 — relit chez Recommand les factures envoyées dont la livraison n'est
# pas encore confirmée (Peppol : accusé du point d'accès d'en face ; email :
# serveur du destinataire). Une erreur sur l'une n'arrête pas les autres.
class SalesInvoiceDeliveryJob < ApplicationJob
  queue_as :default

  def perform
    return unless RecommandConfig.api_key.present? && RecommandConfig.api_secret.present?
    SalesInvoiceDelivery.refreshable.find_each do |invoice|
      SalesInvoiceDelivery.new(invoice).refresh!
    rescue RecommandClient::Error, ArgumentError => e
      Rails.logger.warn("[recommand] facture #{invoice.id} : #{e.message}")
    end
  end
end
