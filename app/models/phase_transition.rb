# 7b.4-V1 T5 (ISC-505, D2) — une transition de phase d'un projet design :
# l'HISTORIQUE vit ici (recordable du projet : auteur, horodatage, de → vers,
# note — commentable, visible dans l'activité) ; la phase courante est
# dénormalisée sur `projects.design_phase` pour lister et filtrer.
class PhaseTransition < ApplicationRecord
  include Recordable

  validates :to_phase, inclusion: { in: Project::DESIGN_PHASES }
  validates :from_phase, inclusion: { in: Project::DESIGN_PHASES }, allow_nil: true
  validate :actually_moves

  def from_label = from_phase && Project.design_phase_label(from_phase)
  def to_label = Project.design_phase_label(to_phase)

  private

  def actually_moves
    errors.add(:to_phase, :same_phase) if to_phase.present? && to_phase == from_phase
  end
end
