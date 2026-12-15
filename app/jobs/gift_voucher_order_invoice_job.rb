# 2026-12-15 : la facture d'une commande entreprise de bons-cadeaux, émise et
# envoyée juste après la commande, hors de la requête publique (Recommand peut
# prendre quelques secondes). Idempotent : `GiftVoucherOrder#invoice!`.
class GiftVoucherOrderInvoiceJob < ApplicationJob
  queue_as :default

  def perform(order)
    order.invoice! unless order.cancelled? || order.paid?
  end
end
