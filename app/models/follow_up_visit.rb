# 7b.4-V1.x T9 (ISC-533) — une visite de suivi : on revient voir, on note ce
# qu'on trouve. Les photos de la visite vivent dans l'album Immich du chantier
# (D13, T8) — pas une seconde photothèque à maintenir.
class FollowUpVisit < ApplicationRecord
  include Recordable

  KINDS = %w[first_year seasonal annual diagnostic handover].freeze

  validates :happened_on, presence: true
  validates :kind, inclusion: { in: KINDS }

  def kind_label = I18n.t("conceptio.followup.visit_kinds.#{kind}")
end
