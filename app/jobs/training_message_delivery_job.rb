# 2026-10-24 — l'envoi d'un email écrit aux participant·es (`TrainingMessage`),
# hors de la requête : les pièces jointes se téléchargent et Gmail répond en
# quelques secondes. Aucune relance automatique (cf. `Academio::TrainingMessages.deliver!`).
class TrainingMessageDeliveryJob < ApplicationJob
  queue_as :default
  discard_on ActiveRecord::RecordNotFound

  def perform(message_id)
    message = TrainingMessage.find(message_id)
    return if message.sent?

    Academio::TrainingMessages.deliver!(message)
  end
end
