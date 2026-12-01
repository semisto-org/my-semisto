# Semos (epic #826 phase 5, D1, D25, ISC-1604) — chaque nuit, les recettes
# encaissées créent leur part au pot commun et la part offerte aux client·es des
# projets de design. Toute la logique vit dans `Semos::InvoiceShares` ; le job
# n'est que l'horloge. Idempotent : relancé la même nuit, il ne trouve plus rien.
class SemosInvoicesJob < ApplicationJob
  queue_as :default

  def perform(on: Date.current)
    result = Semos::InvoiceShares.run!(on: on)
    Rails.logger.info("[semos:factures] #{on} — #{result.granted} part(s), #{result.corrected} correction(s), " \
                      "#{result.withdrawn} retrait(s), #{result.failed} refus")
    result
  end
end
