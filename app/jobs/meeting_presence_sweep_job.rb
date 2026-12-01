# T3 Réunions (ISC-819) — solde le délai de grâce de la présence : une fois la
# grâce écoulée après un départ, on rejoue la section Participants, qui se
# recalcule depuis la fraîcheur des battements. Si la personne est revenue
# entre-temps (rechargement de page), son battement est frais et le rond reste
# vert — le job ne décide rien, il fait juste re-regarder.
class MeetingPresenceSweepJob < ApplicationJob
  queue_as :default

  def perform(schedule_entry)
    schedule_entry.broadcast_participants!
  end
end
