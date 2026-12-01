# Échéancier d'une inscription (2026-10-20) — une échéance se SUIT : son rang,
# le paiement qui la reçoit (un Payment en attente, que la banque ou Stripe
# viendra encaisser), et le jour où la coordination l'a cochée « payée » à la
# main. Le journal des e-mails Academy apprend, lui, à qui se rapporte un rappel
# d'échéance : une ligne par échéance, pas une par inscription.
class EcheancierSuivi < ActiveRecord::Migration[8.1]
  def change
    add_column :payment_installments, :position, :integer, null: false, default: 0
    add_reference :payment_installments, :payment, foreign_key: { on_delete: :nullify }, null: true
    add_column :payment_installments, :marked_paid_at, :datetime

    add_reference :academy_email_deliveries, :payment_installment, foreign_key: { on_delete: :nullify }, null: true
  end
end
