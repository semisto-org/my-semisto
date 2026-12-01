class MemberEnrollmentResource
  include Alba::Resource

  root_key :member_enrollment, :member_enrollments

  # #405 — `structure_id` : la structure du hub à laquelle le membre adhère.
  # Parité 2026-10-05 — `membership_type` (adhérent/effectif) : le changement de
  # type passe désormais aussi par l'API, il doit se relire avec elle.
  attributes :id, :member_id, :hub_id, :structure_id, :status, :joined_on, :left_on, :membership_type,
             # Gouvernance (priorité 4) — le registre des membres : décision de sortie, domicile.
             :leave_reason
  attribute(:address) { |enrollment| enrollment.member.address }
end
