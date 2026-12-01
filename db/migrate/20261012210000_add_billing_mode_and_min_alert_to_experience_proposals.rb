# Semisto Experience, convention v2 (2026-10-12) : le ou la formateur·rice est
# payé·e sur facture OU en volontariat (indemnité légale + solde en Semos), et
# l'annulation sous le minimum n'est plus automatique : la coordination est
# alertée (une fois) et décide.
class AddBillingModeAndMinAlertToExperienceProposals < ActiveRecord::Migration[8.1]
  def change
    add_column :experience_proposals, :billing_mode, :string, default: "invoice", null: false
    add_column :experience_proposals, :below_min_alerted_at, :datetime
  end
end
