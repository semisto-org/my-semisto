module Api
  module V1
    # Tells the website what to charge for a participant so it can create the
    # Stripe Checkout session (with these values in metadata). Terranova stays
    # the source of truth for the amount owed.
    class CheckoutsController < BaseController
      def create
        participant = Recording.in_hub(current_hub).where(recordable_type: "Participant")
                               .find(params.require(:participant_recording_id)).recordable
        outstanding = participant.expected_cents - participant.paid_cents
        render json: {
          participant_id: participant.id,
          amount_cents: [ outstanding, 0 ].max,
          currency: "eur",
          metadata: { participant_id: participant.id, kind: "balance" }
        }, status: :ok
      end
    end
  end
end
