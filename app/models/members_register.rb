# Gouvernance (audit comptable 2026-10-20, priorité 4) — le REGISTRE DES
# MEMBRES d'une structure, tel que le demande l'art. 9:3 du CSA : les membres
# au sens de la loi (chez Semisto, les EFFECTIFS ; les adhérents soutiennent
# sans être membres de l'association), avec nom, domicile, date d'admission,
# et la décision de sortie datée. Se lit depuis le journal des types : un
# membre devenu effectif puis sorti reste au registre.
class MembersRegister
  Row = Data.define(:number, :enrollment, :name, :address, :admitted_on, :left_on, :leave_reason) do
    def current? = left_on.nil? || left_on > Date.current
  end

  attr_reader :structure

  def initialize(structure)
    @structure = structure
  end

  def rows
    @rows ||= enrollments.filter_map { |enrollment| row_for(enrollment) }
      .sort_by { |row| [ row.admitted_on || Date.new(1900), row.name.downcase ] }
      .each_with_index.map { |row, index| row.with(number: index + 1) }
  end

  def current_rows = rows.select(&:current?)
  def missing_address = current_rows.select { |row| row.address.blank? }

  private

  def enrollments
    MemberEnrollment.where(structure: structure)
      .includes(:member, :membership_type_changes)
  end

  # Effectif aujourd'hui, ou l'ayant été (le journal le dit).
  def row_for(enrollment)
    became = enrollment.membership_type_changes.select { |c| c.membership_type == "effectif" }.min_by(&:effective_on)
    return unless became || enrollment.membership_type == "effectif"
    member = enrollment.member
    Row.new(number: nil, enrollment: enrollment, name: member.name.presence || member.email,
            address: member.address.to_s.strip, admitted_on: became&.effective_on || enrollment.joined_on,
            left_on: enrollment.left_on, leave_reason: enrollment.leave_reason)
  end
end
