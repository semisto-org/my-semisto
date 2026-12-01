# Un résultat attendu d'une mission (« 3 visites guidées par mois »), que
# l'admin ou le référent coche quand il est atteint.
class MissionOutcome < ApplicationRecord
  belongs_to :mission, inverse_of: :outcomes
  scope_regime :hub, via: :mission # ISC-204

  validates :title, presence: true, length: { maximum: 200 }

  def achieved? = achieved_at.present?
end
