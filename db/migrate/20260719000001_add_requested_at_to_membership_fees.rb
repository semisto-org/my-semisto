# La demande de cotisation (email de renouvellement/campagne) a-t-elle été ENVOYÉE ?
# Distinct de `created_at` (création de la cotisation) : en préparation, une
# cotisation pending peut exister sans qu'aucun email ne soit parti.
class AddRequestedAtToMembershipFees < ActiveRecord::Migration[8.1]
  def change
    add_column :membership_fees, :requested_at, :datetime
  end
end
