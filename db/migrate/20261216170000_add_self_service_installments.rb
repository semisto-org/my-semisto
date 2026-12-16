# Paiement en plusieurs fois en self-service (2026-12-16) : la session dit si
# elle l'autorise, l'échéancier né du formulaire garde l'engagement et le moyen
# de paiement enregistré chez Stripe, chaque échéance garde l'état de son
# prélèvement.
class AddSelfServiceInstallments < ActiveRecord::Migration[8.1]
  def change
    add_column :projects, :installments_allowed, :boolean, default: false, null: false

    change_table :payment_plans, bulk: true do |t|
      t.boolean :self_service, default: false, null: false
      t.datetime :commitment_accepted_at
      t.string :stripe_customer_id
      t.string :stripe_payment_method_id
      t.string :stripe_payment_method_type
      t.string :payment_method_label
    end

    change_table :payment_installments, bulk: true do |t|
      t.string :debit_status
      t.integer :debit_attempts, default: 0, null: false
      t.date :debit_last_attempt_on
      t.string :debit_failure_reason
      t.datetime :coordination_alerted_at
    end
  end
end
