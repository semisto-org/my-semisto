module Api
  module V1
    # Asking Nova for an answer, from the editor. She prepares, a person sends.
    class MailNovaDraftsController < MailBaseController
      before_action :require_screen!
      before_action { render_error("impersonation_refused", :forbidden) if impersonating? }
      before_action :set_conversation

      # POST {notes?: what is already in the editor}
      def create
        return render_error("personal_mailbox", :unprocessable_content) if @conversation.personal?
        return render_error("nova_unavailable", :service_unavailable) unless MailNova.available?

        draft = MailNovaDraft.ask!(@conversation, by: Current.user, notes: params[:notes])
        render json: { nova_draft: MailNovaDraftResource.new(draft).as_json }, status: :accepted
      end

      def destroy
        MailNovaDraft.where(mail_conversation: @conversation).delete_all
        head :no_content
      end

      private

      def set_conversation
        @conversation = space.conversations.includes(:mailbox).find(params[:id])
      end
    end
  end
end
