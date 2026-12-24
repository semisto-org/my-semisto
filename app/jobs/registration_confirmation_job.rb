# 2026-12-24 : le filet de la confirmation d'inscription retenue le temps du paiement
# en ligne (`Participant::CONFIRMATION_HOLD`). Payée entre-temps, elle est déjà partie
# et ce passage ne fait rien ; sinon elle part avec le reste à régler et le lien.
class RegistrationConfirmationJob < ApplicationJob
  queue_as :default

  def perform(participant_id)
    Participant.find_by(id: participant_id)&.deliver_confirmation_once!
  end
end
