# 2026-10-29 — relève la boîte de réception Recommand.eu : les factures d'achat
# reçues par Peppol entrent dans la file « Factures Peppol » (`RecommandInbox`).
# Tout le réseau vit ICI ou derrière le bouton « Récupérer » : jamais dans une
# requête web ordinaire.
class RecommandInboxJob < ApplicationJob
  queue_as :default

  def perform
    return Rails.logger.info("[recommand] non configuré, boîte non relevée") unless RecommandConfig.configured?

    RecommandInbox.sync_all!.each do |report|
      Rails.logger.info("[recommand] boîte : #{report}")
      report.errors.each { |line| Rails.logger.error("[recommand] document non importé : #{line}") }
    end
  end
end
