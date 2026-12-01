# Food Forest Heroes, étape 4 — l'horloge de la vie des missions : rappel du
# 25, renouvellement à six mois, prise de nouvelles après six semaines. Toute la
# logique vit dans `MissionLife`.
class MissionLifeJob < ApplicationJob
  queue_as :default

  def perform(on: Date.current)
    result = MissionLife.run!(on: on)
    Rails.logger.info("[missions:vie] #{on} : #{result.reminders} rappel(s), #{result.renewals} renouvellement(s), #{result.inactivity} prise(s) de nouvelles, #{result.badges} badge(s)")
    result
  end
end
