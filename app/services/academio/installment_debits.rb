# PRÉLÈVEMENT AUTOMATIQUE DES MENSUALITÉS (2026-12-16).
#
# Une inscription payée en plusieurs fois au formulaire (`PaymentPlan#self_service`)
# a réglé sa première mensualité par Stripe Checkout en enregistrant une carte ou,
# avec Bancontact, un mandat SEPA. Ce service :
#
#   • retient ce moyen de paiement au retour de Stripe (`remember_payment_method!`) ;
#   • prélève chaque mensualité le jour de son échéance (`run`, appelé par le job
#     quotidien `AcademyLifecycleEmailsJob`), puis une seconde fois 3 jours plus
#     tard si la première tentative a échoué ;
#   • traite l'échec (`failed!`) : la personne reçoit un lien pour payer elle-même
#     ou changer de carte ; après le second échec, la relance ; 14 jours après
#     l'échéance, la coordination est alertée.
#
# Décision de Michael (2026-12-16) : une mensualité impayée reste due, la place
# n'est jamais retirée. Rien ici n'annule ni ne suspend une inscription.
#
# Une carte répond tout de suite (payée ou refusée). Un prélèvement SEPA reste
# « en cours » quelques jours : c'est le webhook `payment_intent.succeeded` (ou
# `payment_intent.payment_failed`) qui conclut.
module Academio
  module InstallmentDebits
    RETRY_AFTER_DAYS = 3
    ALERT_AFTER_DAYS = 14
    MAX_ATTEMPTS = 2

    module_function

    # Retour de Stripe Checkout sur une mensualité d'un échéancier en
    # self-service : retient le moyen de paiement que Stripe a enregistré (une
    # carte, ou le mandat SEPA né d'un paiement Bancontact). Idempotent.
    def remember_payment_method!(payment, intent_id)
      plan = payment&.payment_installment&.payment_plan
      return false unless plan&.self_service? && intent_id.present? && Stripe.configured?

      intent = Stripe::PaymentIntent.retrieve({ id: intent_id, expand: [ "latest_charge" ] })
      details = intent.latest_charge&.payment_method_details
      found = method_from(intent, details)
      return false unless found

      plan.update!(stripe_customer_id: intent.customer.presence || plan.stripe_customer_id, **found)
      true
    rescue Stripe::StripeError => e
      Rails.logger.error("[Échéancier] moyen de paiement illisible pour le paiement ##{payment&.id} : #{e.class} #{e.message}")
      false
    end

    def method_from(intent, details)
      return nil unless details

      case details.type
      when "card"
        card = details.card
        { stripe_payment_method_id: intent.payment_method, stripe_payment_method_type: "card",
          payment_method_label: I18n.t("echeancier.method.card", brand: card&.brand.to_s.capitalize, last4: card&.last4) }
      when "bancontact"
        b = details.bancontact
        return nil if b&.generated_sepa_debit.blank?

        { stripe_payment_method_id: b.generated_sepa_debit, stripe_payment_method_type: "sepa_debit",
          payment_method_label: I18n.t("echeancier.method.sepa", last4: b.iban_last4) }
      when "sepa_debit"
        { stripe_payment_method_id: intent.payment_method, stripe_payment_method_type: "sepa_debit",
          payment_method_label: I18n.t("echeancier.method.sepa", last4: details.sepa_debit&.last4) }
      end
    end

    # Le passage quotidien : prélève ce qui tombe aujourd'hui, retente ce qui a
    # échoué il y a 3 jours, alerte la coordination pour ce qui traîne depuis 14.
    def run(on: Date.current)
      return unless Stripe.configured?

      candidates(on).each { |installment| attempt!(installment, on) if attempt_due?(installment, on) }
      overdue_for_alert(on).each { |installment| alert_coordination!(installment) }
    end

    def candidates(on)
      PaymentInstallment.joins(payment_plan: { participant: :recording })
                        .merge(Recording.active.not_in_cancelled_activity)
                        .where(payment_plans: { self_service: true })
                        .where.not(payment_plans: { stripe_payment_method_id: nil })
                        .where(payment_installments: { due_on: (on - 30)..on })
                        .where("payment_installments.debit_attempts < ?", MAX_ATTEMPTS)
                        .preload(:payment, payment_plan: { participant: [ :contact, { recording: :bucket } ] })
                        .to_a
    end

    def attempt_due?(installment, on)
      participant = installment.payment_plan.participant
      return false if participant.status == "cancelled" || installment.paid?
      return false if installment.debit_status == "processing"

      case installment.debit_attempts
      when 0 then true
      when 1 then installment.debit_status == "failed" && installment.due_on + RETRY_AFTER_DAYS <= on
      else false
      end
    end

    # Une tentative de prélèvement. Réservée AVANT l'appel à Stripe (compteur +
    # statut « en cours ») : un job rejoué ne prélève jamais deux fois, la clé
    # d'idempotence Stripe faisant le reste.
    def attempt!(installment, on = Date.current)
      plan = installment.payment_plan
      payment = installment.ensure_pending_payment!
      return false unless payment && plan.auto_debit?

      attempt = installment.debit_attempts + 1
      installment.update!(debit_attempts: attempt, debit_status: "processing", debit_last_attempt_on: on,
                          debit_failure_reason: nil)
      params = {
        amount: payment.amount_cents, currency: "eur",
        customer: plan.stripe_customer_id, payment_method: plan.stripe_payment_method_id,
        # API Stripe « endive » (gem 20+) : `payment_method_types` n'existe plus,
        # c'est `allowed_payment_method_types`.
        allowed_payment_method_types: [ plan.stripe_payment_method_type.presence || "card" ],
        confirm: true, description: payment.description,
        metadata: { payment_id: payment.id, participant_id: payment.participant_id, payment_installment_id: installment.id }
      }
      params[:off_session] = true if params[:allowed_payment_method_types] == [ "card" ]
      intent = Stripe::PaymentIntent.create(params, { idempotency_key: "installment-#{installment.id}-debit-#{attempt}" })
      payment.update!(stripe_payment_intent_id: intent.id,
                      payment_method: plan.stripe_payment_method_type == "sepa_debit" ? "sepa_debit" : "card")

      case intent.status
      when "succeeded" then succeeded!(installment, intent.id)
      when "processing" then true
      else failed!(installment, intent.last_payment_error&.message || intent.status)
      end
    rescue Stripe::StripeError => e
      Rails.logger.warn("[Échéancier] prélèvement refusé pour l'échéance ##{installment.id} : #{e.class} #{e.message}")
      failed!(installment, e.respond_to?(:error) && e.error&.message.present? ? e.error.message : e.message)
      false
    end

    def succeeded!(installment, intent_id)
      installment.update!(debit_status: "succeeded")
      installment.payment&.mark_paid!(payment_intent_id: intent_id)
      true
    end

    # Le prélèvement n'est pas passé (carte refusée tout de suite, ou SEPA rejeté
    # plus tard par le webhook). La personne est prévenue avec un lien pour payer
    # elle-même ; le premier échec annonce le nouvel essai, le second dit qu'il
    # n'y en aura plus.
    def failed!(installment, reason)
      installment.update!(debit_status: "failed", debit_failure_reason: reason.to_s.truncate(250))
      participant = installment.payment_plan.participant
      return false if participant.contact&.email.blank? || participant.status == "cancelled"

      stage = installment.debit_attempts >= MAX_ATTEMPTS ? "debit_failed_again" : "debit_failed"
      kind = stage == "debit_failed" ? "installment_debit_failed" : "installment_overdue"
      return false unless AcademyEmailDelivery.record_once!(participant: participant, kind: kind, payment_installment: installment)

      AcademyMailer.installment_reminder(installment, stage).deliver_later
      true
    end

    def overdue_for_alert(on)
      PaymentInstallment.joins(payment_plan: { participant: :recording })
                        .merge(Recording.active.not_in_cancelled_activity)
                        .where(payment_plans: { self_service: true }, coordination_alerted_at: nil)
                        .where(payment_installments: { due_on: ..(on - ALERT_AFTER_DAYS) })
                        .where.not(payment_installments: { due_on: nil })
                        .preload(:payment, payment_plan: { participant: [ :contact, { recording: :bucket } ] })
                        .to_a
                        .reject { |i| i.paid? || i.payment_plan.participant.status == "cancelled" }
    end

    def alert_coordination!(installment)
      installment.update!(coordination_alerted_at: Time.current)
      AcademyMailer.installment_alert(installment).deliver_later
    end
  end
end
