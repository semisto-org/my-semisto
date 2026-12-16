module Public
  # Webhook Stripe pour le flux de paiement en ligne des inscriptions (Stripe Checkout
  # depuis le formulaire — Bancontact, carte, virement — et Payment Element sur la page
  # de paiement par lien). Non authentifié — Stripe l'appelle directement — et idempotent
  # via `Payment#mark_paid!`. Événements traités :
  #   payment_intent.succeeded                → carte/Bancontact (Payment Element)
  #   checkout.session.completed              → Checkout, paiement immédiat (paid) ;
  #                                             pour le virement, payment_status=unpaid → no-op
  #   checkout.session.async_payment_succeeded → virement bancaire reçu (asynchrone)
  #   checkout.session.async_payment_failed    → virement échoué → reste `pending` (loggé)
  # La signature est vérifiée dès que `STRIPE_WEBHOOK_SECRET` est
  # configuré ; sans secret (dev/staging), l'événement est accepté sans vérification.
  #
  # Distinct de Api::V1::StripeWebhooksController (checkout.session.completed, flux où
  # le site externe crée la Checkout Session).
  class StripeWebhooksController < ActionController::Base
    skip_forgery_protection

    def create
      payload = request.body.read
      return head(:bad_request) unless verified?(payload)

      event = JSON.parse(payload) rescue nil
      return head(:bad_request) if event.nil?

      object = event.dig("data", "object") || {}
      case event["type"]
      when "payment_intent.succeeded"
        handle_succeeded(object)
      when "payment_intent.payment_failed"
        handle_failed(object)
      when "checkout.session.completed", "checkout.session.async_payment_succeeded"
        handle_checkout(object)
      when "checkout.session.async_payment_failed"
        Rails.logger.warn("[Stripe] async payment failed for checkout session #{object["id"]}")
      # Compta automatique (StripeLedger) : payout = virement interne écarté ;
      # remboursement = transaction négative « à rapprocher » (l'avoir reste humain).
      when "payout.paid"
        StripeLedger.record_payout!(
          payout_id: object["id"], balance_cents: payout_balance_cents(object),
          date: Time.at(object["arrival_date"] || object["created"] || Time.current.to_i).to_date
        )
      # Recharge du solde Stripe depuis la banque : virement interne entrant.
      when "topup.succeeded"
        StripeLedger.record_topup!(
          topup_id: object["id"], amount_cents: object["amount"].to_i,
          date: Time.at(object["created"] || Time.current.to_i).to_date,
          description: object["description"]
        )
      when "charge.refunded"
        StripeLedger.record_refund!(
          charge_id: object["id"], amount_cents: object["amount_refunded"].to_i,
          date: Time.at(object["created"] || Time.current.to_i).to_date,
          description: object["description"]
        )
      end
      head :ok
    end

    private

    # L'effet SIGNÉ du payout sur le solde Stripe, lu dans sa balance transaction :
    # c'est la seule source qui distingue un versement vers Triodos (négatif) d'un
    # prélèvement de Triodos qui renfloue un solde négatif (positif). À défaut
    # (Stripe non configuré, API injoignable), le signe de l'objet Payout : son
    # montant est positif quand l'argent part vers la banque.
    def payout_balance_cents(payout)
      bt = payout["balance_transaction"]
      return Stripe::BalanceTransaction.retrieve(bt).amount.to_i if bt.present? && Stripe.configured?

      -payout["amount"].to_i
    rescue Stripe::StripeError => e
      Rails.logger.warn("[Stripe] balance transaction du payout #{payout["id"]} illisible : #{e.message}")
      -payout["amount"].to_i
    end

    def verified?(payload)
      secret = StripeConfig.webhook_secret
      return true if secret.blank? # non configuré → accepte (dev/staging)

      Stripe::Webhook.construct_event(payload, request.headers["Stripe-Signature"].to_s, secret)
      true
    rescue JSON::ParserError, Stripe::SignatureVerificationError
      false
    end

    def handle_succeeded(object)
      intent_id = object["id"].presence
      payment = Payment.find_by(stripe_payment_intent_id: intent_id) if intent_id
      # Repli : l'id du Payment est passé en metadata à la création de l'intent.
      payment ||= Payment.find_by(id: object.dig("metadata", "payment_id"))
      return unless payment

      payment.mark_paid!(payment_intent_id: intent_id) # idempotent
      # Mensualité prélevée (SEPA : l'argent arrive quelques jours après l'essai).
      installment = payment.payment_installment
      installment.update!(debit_status: "succeeded") if installment&.debit_status == "processing"
    end

    # 2026-12-16 — un prélèvement de mensualité rejeté (SEPA refusé par la banque,
    # carte refusée en différé). Seul le PaymentIntent DU prélèvement en cours
    # compte : un ancien essai rejoué ne réécrit rien.
    def handle_failed(object)
      intent_id = object["id"].presence
      payment = Payment.find_by(stripe_payment_intent_id: intent_id) if intent_id
      installment = payment&.payment_installment
      return unless installment && installment.debit_status == "processing" && !payment.paid?

      Academio::InstallmentDebits.failed!(installment, object.dig("last_payment_error", "message") || "payment_failed")
    end

    # Checkout : `completed` arrive pour tous les modes. Paiement immédiat (carte,
    # Bancontact) → payment_status == "paid". Virement → "unpaid" au completed, puis
    # `async_payment_succeeded` à réception des fonds (payment_status == "paid").
    def handle_checkout(object)
      return unless object["payment_status"] == "paid"

      payment = Payment.find_by(stripe_checkout_session_id: object["id"].presence)
      payment ||= Payment.find_by(id: object.dig("metadata", "payment_id"))
      return unless payment

      payment.mark_paid!(payment_intent_id: object["payment_intent"].presence) # idempotent
      # Paiement en plusieurs fois : la carte ou le mandat SEPA enregistré servira
      # aux mensualités suivantes.
      Academio::InstallmentDebits.remember_payment_method!(payment, object["payment_intent"].presence)
    end
  end
end
