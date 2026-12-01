# Automatic check-ins (ISC-3→7). Walks every active check-in question and, for
# each one that is *due* on its per-question cadence, asks the people who should
# be asked — the project's human members minus per-question opt-outs, never Nova.
#
# Notifications go through the spine `Recording#notify!`, so global silence
# ("Shhh…", ISC-5/ISC-197) and per-actor mutes are honoured for free. Hub
# isolation (ISC-25) is structural: a question only fans out to its own
# project's members, and a project belongs to exactly one hub.
#
# Scheduled daily via Solid Queue (config/recurring.yml).
class CheckinAskJob < ApplicationJob
  queue_as :default

  def perform
    # 1051 — le tick est HORAIRE et chaque question part à SON heure
    # (`ask_hour`, fuseau app). Une seule horloge pour tout le run : un tick
    # qui chevauche un changement d'heure ne doit pas juger deux questions à
    # deux heures différentes.
    now = Time.current
    # #1141 — `due?` s'ouvre désormais sur `Question#askable?` : un outil éteint
    # dans son projet, masqué par le produit ou éteint par le hub, un projet
    # archivé ou à la corbeille — et la question se tait, sans que le job ait à
    # se souvenir d'une seule de ces règles. Le `status: "active"` ci-dessous
    # continue d'écarter les questions mises à la corbeille.
    Recording.where(recordable_type: "Question", status: "active")
             .includes(:recordable, :creator, bucket: :hub).find_each do |recording|
      question = recording.recordable
      next unless question.due?(now)

      recording.notify!(kind: "checkin", actor: recording.creator, recipients: question.asked_members.to_a)
      question.update!(last_asked_at: now)
    end
  end
end
