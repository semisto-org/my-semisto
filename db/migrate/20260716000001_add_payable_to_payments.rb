# Epic #355 (P3) — un Payment paie désormais un `payable` polymorphe : l'inscription
# d'un Participant (Academy, existant) OU une MembershipFee (cotisation ASBL, nouveau).
# `participant_id` reste rempli pour les paiements Academy (chemins d'écriture inchangés)
# mais n'est plus obligatoire en base.
class AddPayableToPayments < ActiveRecord::Migration[8.1]
  def up
    add_reference :payments, :payable, polymorphic: true, index: true

    # Backfill : tout paiement existant paie son participant.
    execute <<~SQL
      UPDATE payments SET payable_type = 'Participant', payable_id = participant_id
      WHERE payable_id IS NULL AND participant_id IS NOT NULL
    SQL

    change_column_null :payments, :participant_id, true
  end

  def down
    execute "DELETE FROM payments WHERE participant_id IS NULL"
    change_column_null :payments, :participant_id, false
    remove_reference :payments, :payable, polymorphic: true
  end
end
