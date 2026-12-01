# 7b.4-V1.x T9 (ISC-533) — ce qu'on est venu FAIRE au jardin : tailler, pailler,
# arroser, remplacer. Datée, typée, éventuellement ciblée sur une plante précise
# (sinon elle porte sur tout le jardin).
class Intervention < ApplicationRecord
  include Recordable

  KINDS = %w[pruning mulching watering weeding replacement soil_work harvest other].freeze

  belongs_to :plant_record, optional: true

  validates :happened_on, presence: true
  validates :kind, inclusion: { in: KINDS }

  def kind_label = I18n.t("conceptio.followup.intervention_kinds.#{kind}")
end
