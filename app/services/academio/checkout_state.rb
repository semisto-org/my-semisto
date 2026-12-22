module Academio
  # Où en est, chez Stripe, un paiement en attente (2026-12-22).
  #
  # Une inscription en attente de paiement ne disait pas si la personne avait
  # choisi le virement ou le paiement en ligne, ni si elle était allée au bout de
  # la page Stripe. Le moyen choisi au formulaire vit dans `form_data` ; le reste
  # ne se lit que chez Stripe, sur la session Checkout du paiement :
  #
  #   - `none`              : aucune page Stripe ouverte (le paiement en ligne n'a
  #                           pas démarré, ou Stripe l'a refusé) ;
  #   - `open`              : la page Stripe est ouverte, pas encore validée ;
  #   - `expired`           : la page Stripe a expiré sans être validée ;
  #   - `awaiting_transfer` : virement validé chez Stripe, les fonds ne sont pas
  #                           encore arrivés ; `instructions` porte l'IBAN, la
  #                           référence et la page d'instructions de Stripe ;
  #   - `complete`          : page validée (carte, Bancontact), le webhook suit ;
  #   - `unknown`           : Stripe non configuré ou injoignable.
  #
  # Lecture seule : rien n'est jamais écrit, ni chez nous ni chez Stripe.
  class CheckoutState
    Instructions = Data.define(:iban, :bic, :account_holder, :reference, :amount_cents, :hosted_url)
    State = Data.define(:status, :method, :instructions) do
      def awaiting_transfer? = status == "awaiting_transfer"
    end

    # Le moyen Stripe d'une session, ramené aux moyens du formulaire.
    STRIPE_METHODS = { "customer_balance" => "transfer", "card" => "card", "bancontact" => "bancontact" }.freeze

    def self.for(payment) = new(payment).call

    def initialize(payment)
      @payment = payment
    end

    def call
      return State.new("none", nil, nil) if @payment.stripe_checkout_session_id.blank?
      return State.new("unknown", nil, nil) unless Stripe.configured?

      session = Stripe::Checkout::Session.retrieve(id: @payment.stripe_checkout_session_id, expand: [ "payment_intent" ])
      method = Array(session["payment_method_types"]).filter_map { |t| STRIPE_METHODS[t.to_s] }.first
      status = case session["status"].to_s
      when "open" then "open"
      when "expired" then "expired"
      when "complete"
        instructions = transfer_instructions(session["payment_intent"])
        instructions || method == "transfer" ? "awaiting_transfer" : "complete"
      else "unknown"
      end
      State.new(status, method, instructions)
    rescue StandardError => e
      Rails.logger.warn("[Stripe] état de la session du paiement ##{@payment.id} illisible : #{e.class} #{e.message}")
      State.new("unknown", nil, nil)
    end

    private

    # Les coordonnées que Stripe a données à la personne pour son virement
    # (`next_action.display_bank_transfer_instructions` du PaymentIntent).
    def transfer_instructions(intent)
      return nil unless intent.respond_to?(:[]) && !intent.is_a?(String)

      shown = intent["next_action"]&.[]("display_bank_transfer_instructions")
      return nil unless shown

      iban = Array(shown["financial_addresses"]).map { |a| a["iban"] }.compact.first
      Instructions.new(
        iban: iban&.[]("iban"), bic: iban&.[]("bic"), account_holder: iban&.[]("account_holder_name"),
        reference: shown["reference"], amount_cents: shown["amount_remaining"],
        hosted_url: shown["hosted_instructions_url"]
      )
    end
  end
end
