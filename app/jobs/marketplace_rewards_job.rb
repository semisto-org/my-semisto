# 2026-10-28 — les récompenses de la marketplace restées « à verser » (pot vide,
# portefeuille pas encore ouvert) partent dès que c'est possible : chaque nuit,
# après les crédits du pot commun (`semos_invoices`).
class MarketplaceRewardsJob < ApplicationJob
  queue_as :default

  def perform
    paid = MarketplaceReward.pay_pending!
    Rails.logger.info("[marketplace:récompenses] #{paid} versée(s)")
    paid
  end
end
