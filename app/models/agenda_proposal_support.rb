# Michael, 2026-12-15 : « Les autres participants doivent aussi pouvoir mettre
# un "thumbs up" à un point potentiel de l'ordre du jour, pour indiquer qu'ils
# soutiennent ce point. »
#
# Un soutien = une personne × une proposition (index unique). La garde vit ICI,
# au modèle, comme celles de la proposition : l'écran et l'API passent par
# `AgendaProposal#support!` / `#unsupport!`, qui la rejouent sur l'utilisateur
# reçu. L'auteur ne soutient pas son propre point (il le porte déjà).
class AgendaProposalSupport < ApplicationRecord
  belongs_to :agenda_proposal
  belongs_to :user

  validates :user_id, uniqueness: { scope: :agenda_proposal_id }

  after_commit -> { AgendaProposal.broadcast(agenda_proposal&.schedule_entry) }
end
