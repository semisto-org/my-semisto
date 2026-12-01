# Un indicateur d'impact FACULTATIF (Michael : une mission de coordination n'en
# a pas) : « arbres plantés », 120 sur 300.
class MissionIndicator < ApplicationRecord
  belongs_to :mission, inverse_of: :indicators
  scope_regime :hub, via: :mission # ISC-204

  validates :name, presence: true, length: { maximum: 80 }
  validates :unit, length: { maximum: 30 }
  validates :target, numericality: { greater_than: 0 }, allow_nil: true
  validates :value, numericality: { greater_than_or_equal_to: 0 }

  # La part atteinte, de 0 à 100, quand une cible existe.
  def percent
    return nil unless target&.positive?
    [ (value.to_d / target * 100).round, 100 ].min
  end
end
