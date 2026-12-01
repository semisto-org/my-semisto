# Semisto Experience (convention v2, 2026-10-12) — chaque matin, alerte la
# coordination des sessions des sept prochains jours qui n'ont pas atteint
# leur minimum (Experience::MinAlert). L'annulation reste sa décision.
class ExperienceMinAlertJob < ApplicationJob
  queue_as :default

  def perform
    Experience::MinAlert.run!
  end
end
