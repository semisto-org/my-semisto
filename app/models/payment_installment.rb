# Une échéance d'un échéancier (`PaymentPlan`) : un montant, une date, et le
# Payment qui la reçoit. « Payée » se LIT (ce qui la couvre, voir
# `PaymentPlan#covered_cents`) ; seul le clic de la coordination s'écrit
# (`marked_paid_at`), pour pouvoir être défait par le même geste.
class PaymentInstallment < ApplicationRecord
  belongs_to :payment_plan, inverse_of: :payment_installments
  belongs_to :payment, optional: true
  has_many :academy_email_deliveries, dependent: :nullify

  validates :amount_cents, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: 2_147_483_647 }

  # Les deux rappels automatiques, en jours autour de l'échéance. LA RÈGLE VIT
  # ICI : le job l'applique, la sous-page « Emails » l'annonce.
  UPCOMING_LEAD_DAYS = 7
  OVERDUE_LAG_DAYS = 3

  class NotMarkable < StandardError; end

  def amount_euros = amount_cents.to_i / 100.0
  def covered_cents = payment_plan.covered_cents.fetch(id, 0)
  def remaining_cents = [ amount_cents.to_i - covered_cents, 0 ].max
  def paid? = remaining_cents.zero?
  def partially_paid? = !paid? && covered_cents.positive?
  def overdue?(today = Date.current) = !paid? && due_on.present? && due_on < today

  # :paid, :overdue, :partial, :upcoming — ce que dit la pastille.
  def state(today = Date.current)
    return :paid if paid?
    return :overdue if overdue?(today)
    return :partial if partially_paid?

    :upcoming
  end

  # Le lien de paiement de cette échéance (nil si rien n'est à payer en ligne).
  def payable_payment = (payment if payment&.payable?)

  # Le paiement en attente de l'échéance, créé s'il manque (plan posé avant
  # 2026-10-20, ou retiré entre-temps). Le rappel doit toujours porter un lien.
  def ensure_pending_payment!
    return nil if paid?
    return payment if payment&.status == "pending"

    participant = payment_plan.participant
    update!(payment: participant.payments.create!(amount_cents: remaining_cents, status: "pending", kind: "balance"))
    payment
  end

  # LA COORDINATION COCHE « PAYÉE » : l'argent est arrivé hors de Terranova
  # (virement vu sur le compte, liquide). Le Payment de l'échéance est encaissé
  # pour ce qui restait dû — c'est lui qui compte dans « payé », au Bilan comme
  # partout.
  def mark_paid!
    raise NotMarkable, I18n.t("echeancier.errors.already_paid") if paid?

    transaction do
      pay = payment if payment&.status == "pending"
      if pay
        pay.update!(amount_cents: remaining_cents) if pay.amount_cents != remaining_cents
        pay.mark_paid!(by_hand: true)
      else
        pay = payment_plan.participant.payments.create!(amount_cents: remaining_cents, status: "paid",
                                                        kind: "balance", paid_at: Time.current)
        update!(payment: pay)
      end
      update!(marked_paid_at: Time.current)
    end
    payment_plan.reset_coverage!
    true
  end

  # Défaire SON propre clic, et rien d'autre : un paiement passé par Stripe ou
  # encaissé au Rapprochement bancaire ne se décoche pas d'ici.
  def unmarkable? = marked_paid_at.present? && payment&.paid? && !payment.stripe?

  def unmark_paid!
    raise NotMarkable, I18n.t("echeancier.errors.not_unmarkable") unless unmarkable?

    transaction do
      payment.update!(status: "pending", paid_at: nil, payment_method: nil)
      update!(marked_paid_at: nil)
    end
    payment_plan.reset_coverage!
    true
  end
end
