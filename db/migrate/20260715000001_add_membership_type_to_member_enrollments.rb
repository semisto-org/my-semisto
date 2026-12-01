# Epic #355 — Phase 1. Le type d'adhésion (adhérent/effectif) porté par l'enrollment.
# La colonne `status` actif/inactif existante n'est ni utilisée ni modifiée (notion
# abandonnée — on raisonne « en ordre de cotisation »).
class AddMembershipTypeToMemberEnrollments < ActiveRecord::Migration[8.1]
  def change
    add_column :member_enrollments, :membership_type, :string, null: false, default: "adherent"
  end
end
