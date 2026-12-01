# Semos (epic #826, D7, ISC-1610) — chaque nuit, AVANT l'émission, le contrôle
# relit les heures « Semos » à créditer, retient ce qui sort des règles fixes et
# revérifie la chaîne du registre. Toute la logique vit dans `Semos::Control` ;
# le job n'est que l'horloge. S'il ne tourne pas, l'émission crédite quand même
# (fail-open, D7).
class SemosControlJob < ApplicationJob
  queue_as :default

  def perform(on: Date.current)
    result = Semos::Control.run!(on: on)
    Rails.logger.info("[semos:controle] #{on} — #{result.flagged} signalement(s), #{result.lifted} levé(s), " \
                      "chaîne #{result.chain_ok ? 'vérifiée' : 'ROMPUE'}")
    result
  end
end
