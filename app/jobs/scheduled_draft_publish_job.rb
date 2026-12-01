# ISC-159 — publie les brouillons dont l'heure est venue.
#
# Récurrent (toutes les 5 minutes) plutôt qu'un job par brouillon : une
# programmation qu'on déplace ou qu'on annule n'a alors rien à défaire dans la
# file, et un worker redémarré ne perd aucune échéance — il rattrape au passage
# suivant tout ce qui est dû, y compris ce qui l'est depuis hier.
class ScheduledDraftPublishJob < ApplicationJob
  queue_as :default

  def perform(now: Time.current)
    Draft.due(now).find_each do |draft|
      publish(draft)
    end
  end

  private

  # Un brouillon qui casse ne doit pas retenir les autres : son échéance est
  # passée, la file est partagée. On journalise et on continue.
  # #787 — le job publiait les documents et DÉSARMAIT tout le reste : un
  # brouillon de message programmé ne partait donc jamais, en silence. Il
  # publie maintenant les deux genres, et ne désarme que ce qui n'a nulle part
  # où aller — un brouillon sans destination enregistrée.
  def publish(draft)
    return draft.update!(publish_at: nil) unless draft.destination

    draft.publish!
  rescue StandardError => e
    Rails.logger.error("ScheduledDraftPublishJob: brouillon #{draft.id} non publié — #{e.class}: #{e.message}")
  end
end
