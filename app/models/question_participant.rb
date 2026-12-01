# 1051 §3.2 — « Select participants (who gets asked) » : la sélection
# explicite des interrogés d'une question, posée au composer et modifiable à
# l'édition. Une question SANS ligne interroge tout le projet (défaut
# historique, nouveaux membres compris) ; dès qu'une sélection existe, seuls
# les sélectionnés sont interrogés. Distinct de CheckinOptout : la sélection
# est le geste du CRÉATEUR, l'opt-out celui de la PERSONNE — et l'opt-out
# gagne toujours. Même patron d'annexe : la FK pointe le RECORDING.
class QuestionParticipant < ApplicationRecord
  belongs_to :question_recording, class_name: "Recording"
  belongs_to :user

  validates :user_id, uniqueness: { scope: :question_recording_id }
end
