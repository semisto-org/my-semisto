module Api
  module V1
    module Participants
      # Parité — l'ÉCHÉANCIER d'une inscription : le poser ou le remplacer
      # (`installments`, ou l'ancienne forme acompte + solde), l'envoyer à la
      # personne, le retirer. Jumeau de `PaymentPlansController`, par les mêmes
      # méthodes du modèle. La lecture : `GET /payments/plans?participant_id=`.
      class PaymentPlansController < TrainingToolController
        before_action :load_participant

        def create
          plan = PaymentPlan.define!(@participant, rows_from_params)
          render json: { payment_plan: plan.api_payload }, status: :created
        rescue PaymentPlan::Invalid => e
          render_error("invalid_payment_plan", :unprocessable_content, message: e.message)
        end

        # Envoie l'échéancier à la personne, copie à la coordination.
        def deliver
          plan = @participant.payment_plan
          return render_error("no_payment_plan", :not_found) unless plan
          return render_error("no_email", :unprocessable_content) unless plan.deliver_to_participant!

          render json: { payment_plan: plan.api_payload, sent_to: @participant.contact.email }
        end

        def destroy
          plan = @participant.payment_plan
          return render_error("no_payment_plan", :not_found) unless plan

          plan.remove!
          head :no_content
        end

        private

        def load_participant
          @participant = find_writable!("Participant", params[:participant_id]).recordable
        end

        # `installments: [{ amount_cents | amount_euros, due_on, label }]`, sinon
        # l'ancienne forme `deposit_euros` / `balance_euros`.
        def rows_from_params
          raw = params[:installments]
          if raw.present?
            list = raw.respond_to?(:values) && !raw.is_a?(Array) ? raw.values : Array(raw)
            return list.map do |row|
              row = row.respond_to?(:permit) ? row.permit(:amount_cents, :amount_euros, :due_on, :label) : row
              cents = row[:amount_cents].presence&.to_i || PaymentPlan.euros_to_cents(row[:amount_euros])
              { label: row[:label], amount_cents: cents, due_on: row[:due_on] }
            end
          end

          [ { label: I18n.t("echeancier.labels.deposit"), amount_cents: PaymentPlan.euros_to_cents(params[:deposit_euros]), due_on: params[:deposit_due_on] },
            { label: I18n.t("echeancier.labels.balance"), amount_cents: PaymentPlan.euros_to_cents(params[:balance_euros]), due_on: params[:balance_due_on] } ]
        end
      end
    end
  end
end
