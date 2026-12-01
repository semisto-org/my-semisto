# #746 — la jointure « qui organise ». Au registre exact de
# `ScheduleEntryParticipant`, plus le marqueur d'idempotence du rappel J-5.
class ScheduleEntryOrganizer < ApplicationRecord
  # ISC-1072 (#1170) — « aucune action qui crée des données sur le projet ».
  # Cette annexe hors-spine vit dans un projet comme le reste : elle passe donc
  # par la même garde, et un lecteur non membre s'y voit refuser au MODÈLE.
  include ProjectWriteGuarded

  belongs_to :schedule_entry
  belongs_to :user

  validates :user_id, uniqueness: { scope: :schedule_entry_id }

  # Le rappel J-5 est-il déjà parti pour ce couple ? Le job tourne tous les
  # jours ; sans ce marqueur il rappellerait cinq matins de suite.
  scope :not_yet_reminded, -> { where(reminded_at: nil) }

  # ISC-1072 (#1170) — le projet dont l'appartenance gouverne cette écriture.
  def projet_garde_ecriture = schedule_entry&.bucket
end
