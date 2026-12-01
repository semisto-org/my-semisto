# Food Forest Heroes, étape 7 — relit la génération d'un écusson jusqu'à ce
# qu'elle aboutisse (toute la logique vit dans `MissionCrest`).
class MissionCrestJob < ApplicationJob
  queue_as :default

  def perform(mission)
    done = MissionCrest.new(mission).poll!
    MissionCrestJob.set(wait: 10.seconds).perform_later(mission) unless done
  end
end
