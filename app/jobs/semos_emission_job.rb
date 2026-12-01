# Semos (epic #826 phase 4, D7, ISC-1603) — chaque nuit, les heures pointées en
# « Semos » deviennent des Semos sur le portefeuille de qui les a données.
# Toute la logique vit dans `Semos::Emission` ; le job n'est que l'horloge.
# Idempotent : relancé la même nuit, il ne trouve plus rien à créditer.
class SemosEmissionJob < ApplicationJob
  queue_as :default

  def perform(on: Date.current)
    result = Semos::Emission.run!(on: on)
    Rails.logger.info("[semos:emission] #{on} — #{result.granted} crédit(s), #{result.corrected} correction(s), " \
                      "#{result.withdrawn} retrait(s), #{result.failed} refus")
    result
  end
end
