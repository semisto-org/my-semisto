# 2026-10-24 — UNE PERSONNE face à un `TrainingMessage` : elle l'a reçu (à
# l'envoi ou en rattrapage), ou elle a été décochée à l'envoi (`excluded`).
#
# L'ABSENCE de ligne est ce qui compte pour le rattrapage : une inscription
# arrivée après l'envoi n'en a pas, et l'onglet « Emails » propose de lui
# renvoyer ce qu'elle a manqué (`TrainingMessages::CatchUp`). Une personne
# décochée exprès, elle, porte sa ligne `excluded` : on ne la relance pas.
class TrainingMessageRecipient < ApplicationRecord
  belongs_to :training_message, inverse_of: :recipients
  belongs_to :participant

  validates :participant_id, uniqueness: { scope: :training_message_id }

  scope :delivered, -> { where(excluded: false) }
end
