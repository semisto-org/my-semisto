# Semos (epic #826 phase 8, D28, D35, ISC-1608) — l'historique reconnu : les
# heures données avant l'ouverture des Semos, créditées un peu chaque mois sur
# l'étalement ratifié. Toute la logique vit dans `Semos::History` ; le job n'est
# que l'horloge. Il passe chaque nuit, avant la fonte : un mois déjà servi est
# sauté, une nuit manquée (ou un portefeuille activé en cours de route) est
# rattrapée la suivante.
class SemosHistoryJob < ApplicationJob
  queue_as :default

  def perform(on: Date.current)
    result = Semos::History.run!(on: on)
    Rails.logger.info("[semos:historique] #{on} — #{result.granted} crédit(s), #{result.failed} refus")
    result
  end
end
