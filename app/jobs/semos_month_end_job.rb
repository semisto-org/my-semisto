# Semos (epic #826 phase 6, D4, D14, D27, ISC-1605) — la fin de mois : la fonte
# des soldes positifs et la destruction des Semos honorés par les pôles. Toute
# la logique vit dans `Semos::MonthEnd` ; le job n'est que l'horloge. Il passe
# chaque nuit, après les crédits : une fin de mois déjà passée est sautée, une
# nuit manquée est rattrapée la suivante.
class SemosMonthEndJob < ApplicationJob
  queue_as :default

  def perform(on: Date.current)
    result = Semos::MonthEnd.run!(on: on)
    Rails.logger.info("[semos:fin-de-mois] #{on} — #{result.melted} fonte(s), #{result.burned} destruction(s), #{result.failed} refus")
    result
  end
end
