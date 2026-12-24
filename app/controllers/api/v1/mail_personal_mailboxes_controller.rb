module Api
  module V1
    # One's own mailbox, connected and taken away by its owner alone. Nobody does
    # it in someone else's name.
    class MailPersonalMailboxesController < MailBaseController
      include MailboxAuthorization

      before_action :require_screen!
      before_action { render_error("impersonation_refused", :forbidden) if impersonating? }

      # POST /mail/personal-mailbox/authorization : for the first time, or again.
      def authorization = leave_for_google(mailbox: space.personal_mailbox, personal: true)

      # Our copy is erased at once; nothing changes in Gmail. What was shared with
      # the team stays with the team.
      def destroy
        mailbox = space.personal_mailbox or raise ActiveRecord::RecordNotFound
        moving = MailTransfer.moving.where(from_mailbox: mailbox).or(MailTransfer.moving.where(to_mailbox: mailbox))
        return render_error("being_moved", :conflict) if moving.exists?

        mailbox.destroy!
        head :no_content
      end
    end
  end
end
