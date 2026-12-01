# 2026-10-24 (Michael) — chaque matin, prévient quand un projet de design en
# cours glisse vers une perte (Financio::DesignLossAlert).
class DesignLossAlertJob < ApplicationJob
  queue_as :default

  def perform
    Financio::DesignLossAlert.run!
  end
end
