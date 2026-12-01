# Epic #355 — Phase 1. Une ligne du journal de type d'un enrollment (adhérent/effectif
# à une date effective). Annexe d'un MemberEnrollment (hérite son scope hub via lui) —
# pas de scope_regime déclaré.
class MembershipTypeChange < ApplicationRecord
  belongs_to :member_enrollment

  validates :membership_type, inclusion: { in: MemberEnrollment::MEMBERSHIP_TYPES }
  validates :effective_on, presence: true
end
