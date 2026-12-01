# Le hub produit « Terranova » (Hub::PRODUCT_SLUG) n'est pas une association.
# Son admin de provisioning (le premier superadmin) y avait pourtant reçu une
# adhésion « Membre adhérent » automatique, que « Mon adhésion » affichait comme
# une cotisation à une ASBL. Le code n'en crée plus (`MemberEnrollment.ensure_for!`) ;
# on retire celles déjà posées, À CONDITION qu'elles ne portent rien (ni
# cotisation, ni demande d'effectif, ni candidature) — une adhésion avec un historique reste.
class RemoveProductHubEnrollments < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL
      DELETE FROM membership_type_changes
      WHERE member_enrollment_id IN (#{vides})
    SQL
    execute "DELETE FROM member_enrollments WHERE id IN (#{vides})"
  end

  def down
    # Rien à rétablir : ces adhésions n'auraient jamais dû exister.
  end

  private

  def vides
    <<~SQL
      SELECT e.id FROM member_enrollments e
      JOIN hubs h ON h.id = e.hub_id
      WHERE h.slug = 'terranova'
        AND NOT EXISTS (SELECT 1 FROM membership_fees f WHERE f.member_enrollment_id = e.id)
        AND NOT EXISTS (SELECT 1 FROM effectif_requests r WHERE r.member_enrollment_id = e.id)
        AND NOT EXISTS (SELECT 1 FROM membership_applications a WHERE a.member_enrollment_id = e.id)
    SQL
  end
end
