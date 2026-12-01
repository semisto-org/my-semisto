# T3 Réunions (ISC-819/820) — la présence d'une personne sur la page d'un
# événement. `last_seen_at` est rafraîchi par le battement du canal
# MeetingPresenceChannel ; « présent » = battement plus frais que le délai de
# grâce (ScheduleEntry::PRESENCE_GRACE) — on ne marque jamais absent sur un
# simple unsubscribe, un rechargement de page ne fait pas clignoter le rond.
# `attended_at` fige le moment où la personne a été VUE pendant que la réunion
# tournait : c'est la mémoire des « présents réels », qui survit à la réunion.
class MeetingPresence < ApplicationRecord
  # ISC-1072 (#1170) — « aucune action qui crée des données sur le projet ».
  # Cette annexe hors-spine vit dans un projet comme le reste : elle passe donc
  # par la même garde, et un lecteur non membre s'y voit refuser au MODÈLE.
  include ProjectWriteGuarded

  belongs_to :schedule_entry
  belongs_to :user

  scope :fresh, -> { where(last_seen_at: ScheduleEntry::PRESENCE_GRACE.ago..) }
  scope :attended, -> { where.not(attended_at: nil) }

  # ISC-1072 (#1170) — le projet dont l'appartenance gouverne cette écriture.
  def projet_garde_ecriture = schedule_entry&.bucket
end
