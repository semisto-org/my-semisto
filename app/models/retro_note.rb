# Un post-it d'une rétro (2026-10-27). Son texte est le TITRE de son recording
# (cherchable comme tout le reste) ; son `kind` dit où il est collé :
#   • Étape 1 — Timeline : `high` (vert, moment fort), `low` (rouge, moment
#     difficile) ;
#   • Étape 3 — KISS : `keep`, `improve`, `start`, `stop`.
# Les pistes KISS se votent (3 gommettes par personne et par rétro) : les
# votants sont gardés sur le post-it, sans table à part.
class RetroNote < ApplicationRecord
  include Recordable

  TIMELINE_KINDS = %w[high low].freeze
  KISS_KINDS = %w[keep improve start stop].freeze
  KINDS = (TIMELINE_KINDS + KISS_KINDS).freeze

  validates :kind, inclusion: { in: KINDS }

  def kiss? = KISS_KINDS.include?(kind)
  # L'écran de la rétro où vit ce post-it.
  def step = kiss? ? "kiss" : "timeline"
  def votes_count = voter_ids.size
  def voted_by?(user) = user && voter_ids.include?(user.id)
  # Le texte d'un post-it ne se réécrit que par son auteur (le PATCH de l'API
  # lit ce prédicat, comme pour un commentaire).
  def editable_by?(user) = user.present? && recording&.creator_id == user.id

  # Voter ou retirer son vote. Le plafond (3 gommettes par rétro) se lit sur la
  # rétro : c'est elle qui sait combien la personne en a déjà posé.
  def vote!(user, on:)
    return true unless kiss?
    if on
      return true if voted_by?(user)
      return false if recording.parent.recordable.votes_left(user) <= 0
      update!(voter_ids: voter_ids + [ user.id ])
    else
      update!(voter_ids: voter_ids - [ user.id ])
    end
    true
  end
end
