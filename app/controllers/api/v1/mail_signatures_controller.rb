module Api
  module V1
    # What the caller signs their emails with.
    class MailSignaturesController < MailBaseController
      before_action :require_screen!, only: :update
      before_action(only: :update) { render_error("impersonation_refused", :forbidden) if impersonating? }

      # GET /mail/signature
      def show
        render json: { signature: signature.body, suggestion: MailSignature.suggested_to(Current.user, current_hub) }
      end

      # PATCH /mail/signature; an empty one goes back to the first name.
      def update
        signature.body = params[:body]
        if signature.body.blank?
          signature.destroy! if signature.persisted?
          return render json: { signature: nil }
        end
        return render_error("invalid_signature", :unprocessable_content) unless signature.save

        render json: { signature: signature.body }
      end

      private

      def signature = @signature ||= MailSignature.find_or_initialize_by(user: Current.user, hub: current_hub)
    end
  end
end
