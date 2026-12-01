class Attendance < ApplicationRecord
  # ISC-1072 (#1170) — « aucune action qui crée des données sur le projet ».
  # Cette annexe hors-spine vit dans un projet comme le reste : elle passe donc
  # par la même garde, et un lecteur non membre s'y voit refuser au MODÈLE.
  include ProjectWriteGuarded

  belongs_to :schedule_entry
  belongs_to :participant

  validates :schedule_entry_id, uniqueness: { scope: :participant_id }

  # ISC-841 — UNE CELLULE de la matrice des présences. Nouvelle → présent ; sinon
  # bascule présent ⇄ absent. Partagé par l'écran (Turbo Stream) et l'API.
  def self.toggle!(schedule_entry:, participant:)
    attendance = find_or_initialize_by(schedule_entry: schedule_entry, participant: participant)
    attendance.present = attendance.new_record? ? true : !attendance.present
    attendance.save!
    attendance
  end

  # ISC-1072 (#1170) — le projet dont l'appartenance gouverne cette écriture.
  def projet_garde_ecriture = schedule_entry&.bucket
end
