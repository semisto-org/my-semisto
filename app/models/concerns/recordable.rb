# Mixed into every delegated content type (Message, Comment, MessageBoard, …).
# Gives the recordable its back-reference to the polymorphic Recording wrapper
# and convenient delegations to the shared columns living on the Recording.
module Recordable
  extend ActiveSupport::Concern

  included do
    # ISC-1072 (#1170) — la garde d'écriture suit la spine jusqu'au CONTENU.
    # Cocher une to-do, éditer un document, changer un titre : ces écritures-là
    # touchent le recordable et jamais son `Recording`. Sans cette ligne, la
    # garde de la spine ne verrait que les créations.
    include ProjectWriteGuarded

    has_one :recording, as: :recordable, touch: true, inverse_of: :recordable, dependent: :destroy

    # #651 — les références se synchronisent à CHAQUE écriture, pour TOUS les
    # recordables. Elles ne vivaient que dans `messages#create` et
    # `messages#update` : un lien posé dans un document, une note de tâche, un
    # commentaire d'API ou un import ne créait rien. Écrit une fois ici, le
    # geste suit la spine — écran, API, mailbox et jobs déclenchent le même.
    #
    # `after_save_commit` et non `after_save` : le corps riche est une
    # association autosave, écrite APRÈS le record — avant le commit, on lirait
    # l'ancien texte, donc les références du corps PRÉCÉDENT.
    after_save_commit :sync_recording_references
  end

  def sync_recording_references
    recording&.sync_references!
  rescue StandardError => e
    # Une référence est un CONFORT de lecture : elle ne doit jamais faire
    # échouer l'écriture qui l'a déclenchée. On journalise et on laisse passer —
    # le rattrapage existe (`rails references:backfill`).
    Rails.logger.warn("[RecordingReference] sync échouée pour #{self.class.name}##{id} : #{e.class} #{e.message}")
  end

  # NB: we intentionally do NOT delegate :status — some recordables (e.g. Participant)
  # have their own domain status column, distinct from the Recording lifecycle status.
  delegate :bucket, :creator, :parent, :title, to: :recording, allow_nil: true

  # ISC-1072 (#1170) — le projet du recordable, c'est celui de son recording.
  # Nul tant que la spine n'est pas posée : `Recording.compose!` sauve le
  # recordable AVANT son recording, et c'est le recording lui-même qui refermera
  # la porte une fraction de seconde plus tard.
  def projet_garde_ecriture = recording&.bucket
end
