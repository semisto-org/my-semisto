module Api
  module V1
    # Receives Stripe events (the Checkout session is created site-side; Terranova
    # owns Payment). Unauthenticated — Stripe calls it directly — and idempotent
    # via the session id. Signature verification kicks in once STRIPE_WEBHOOK_SECRET
    # + the `stripe` gem are configured (graceful no-verify in their absence).
    class StripeWebhooksController < ActionController::API
      def create
        payload = request.body.read
        return head :bad_request unless verified?(payload)

        event = JSON.parse(payload) rescue {}
        handle_checkout_completed(event["data"]&.dig("object") || {}) if event["type"] == "checkout.session.completed"
        head :ok
      end

      private

      def verified?(payload)
        secret = ENV["STRIPE_WEBHOOK_SECRET"].presence
        return true if secret.nil? # not configured yet → accept (dev/staging)
        # With the stripe gem present, verify the signature header here.
        defined?(Stripe) ? verify_signature(payload, secret) : true
      end

      def verify_signature(payload, secret)
        Stripe::Webhook.construct_event(payload, request.headers["Stripe-Signature"], secret)
        true
      rescue StandardError
        false
      end

      def handle_checkout_completed(session)
        meta = session["metadata"] || {}
        participant = Participant.find_by(id: meta["participant_id"])
        return unless participant

        payment = Payment.find_or_initialize_by(reference: session["id"])
        payment.update!(
          participant: participant,
          amount_cents: session["amount_total"] || meta["amount_cents"].to_i,
          status: "paid", kind: meta["kind"].presence || "full", paid_at: Time.current
        )
      end
    end
  end
end
