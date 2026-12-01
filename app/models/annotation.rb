# 7b.4-V1 T7a (ISC-501) — un commentaire ancré au plan (épingle x/y sur la
# scène Concept). Successeur du legacy design_annotations. Le fil de réponses
# est la spine standard (Comments sur le Recording) ; résolu = retiré du plan,
# conservé aux archives (filtre « Résolus »).
class Annotation < ApplicationRecord
  include Recordable

  validates :body, presence: true
  validates :x, :y, numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: 1 }

  def resolved? = resolved
end
