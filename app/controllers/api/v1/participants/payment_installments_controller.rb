module Api
  module V1
    module Participants
      # Parité — cocher une échéance « payée » (argent reçu hors de Terranova),
      # ou défaire ce clic. Jumeau de `PaymentInstallmentsController`.
      class PaymentInstallmentsController < TrainingToolController
        # Cocher une échéance payée est un geste d'argent : refusé en prise d'identité.
        before_action :refuse_impersonation_for_payments!, only: %i[mark_paid unmark_paid]
        before_action :load_installment

        def mark_paid
          @installment.mark_paid!
          render json: { payment_plan: @installment.payment_plan.api_payload }
        rescue PaymentInstallment::NotMarkable => e
          render_error("already_paid", :unprocessable_content, message: e.message)
        end

        def unmark_paid
          @installment.unmark_paid!
          render json: { payment_plan: @installment.payment_plan.api_payload }
        rescue PaymentInstallment::NotMarkable => e
          render_error("not_unmarkable", :unprocessable_content, message: e.message)
        end

        private

        # L'échéance n'existe qu'au travers de SON inscription : un id d'un autre
        # échéancier tombe en 404.
        def load_installment
          participant = find_writable!("Participant", params[:participant_id]).recordable
          plan = participant.payment_plan or raise ActiveRecord::RecordNotFound
          @installment = plan.payment_installments.find { |i| i.id == params[:id].to_i } or raise ActiveRecord::RecordNotFound
        end
      end
    end
  end
end
