# Journal des emails sortants (2026-10-27) — les lignes de plus de
# EmailDelivery::RETENTION partent chaque nuit. Le journal sert à dépanner un
# envoi récent ; garder des adresses au-delà n'apporterait rien.
class EmailDeliveryPurgeJob < ApplicationJob
  queue_as :default

  def perform
    EmailDelivery.purge!
  end
end
