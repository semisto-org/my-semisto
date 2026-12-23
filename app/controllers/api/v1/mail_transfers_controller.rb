module Api
  module V1
    # A conversation moves to another mailbox, in Gmail too: like sending, only
    # the screen does it, and nobody does it in someone else's name.
    class MailTransfersController < MailBaseController
      before_action :require_screen!
      before_action { render_error("impersonation_refused", :forbidden) if impersonating? }

      # POST /mail/conversations/:id/transfer {mailbox_id, assignee_id?}
      def create
        conversation = space.conversations.includes(:mailbox, :assignee).find(params[:id])
        mailbox = space.mailboxes.find(params.require(:mailbox_id))
        assignee = params[:assignee_id].presence && space.people.find(params[:assignee_id])
        MailTransfer.start!(conversation, to: mailbox, by: Current.user)
        conversation.assign!(assignee, by: Current.user) if params.key?(:assignee_id)
        render json: { conversation: space.present([ conversation ]).first }
      rescue MailTransfer::Refused => e
        render_error(e.message, e.message.in?(%w[being_moved being_answered]) ? :conflict : :unprocessable_content)
      end
    end
  end
end
