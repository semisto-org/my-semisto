module Api
  module V1
    # Into the trash or among the spam, and back; in Gmail too. Like sending, only
    # the screen does it, and nobody does it in someone else's name.
    class MailBinsController < MailBaseController
      before_action :require_screen!
      before_action { render_error("impersonation_refused", :forbidden) if impersonating? }

      rescue_from(MailConversation::Refused) { |e| render_error(e.message, e.message.in?(%w[being_moved being_answered]) ? :conflict : :unprocessable_content) }

      # POST /mail/conversations/:id/bin {as: trash (default) or spam}
      def create
        as = params.fetch(:as, "trash")
        return render_error("invalid_bin", :unprocessable_content) unless as.in?(MailBin::BINS)

        conversation = space.conversations.find(params[:id])
        conversation.bin!(as, by: Current.user)
        render_conversation(conversation)
      end

      # DELETE: back in its mailbox, with the status it had.
      def destroy
        conversation = space.binned.find(params[:id])
        conversation.restore!
        render_conversation(conversation)
      end

      private

      def render_conversation(conversation) = render(json: { conversation: space.present([ conversation.reload ]).first })
    end
  end
end
