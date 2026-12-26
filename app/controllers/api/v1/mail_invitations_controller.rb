module Api
  module V1
    # « Oui », « Peut-être », « Non »: an email leaves to the organizer at once. Only
    # the screen sends, and nobody answers in someone else's name.
    class MailInvitationsController < MailBaseController
      before_action :require_screen!
      before_action { render_error("impersonation_refused", :forbidden) if impersonating? }

      # POST /mail/invitations/:id/answer {answer: accepted, tentative or declined}
      def answer
        return render_error("invalid_answer", :unprocessable_content) unless params[:answer].in?(MailInvitation::ANSWERS)

        invitation = MailInvitation.where(mail_message_id: space.messages.select(:id)).find(params[:id])
        return render_error("not_answerable", :conflict) unless invitation.answerable?

        Mailboxes::InvitationAnswer.new(invitation, params[:answer], by: Current.user).call
        render json: { invitation: MailInvitationResource.new(invitation.reload).as_json }
      rescue Mailboxes::ApiError => e
        invitation.mailbox.access_lost!(e.message) if e.access_lost?
        render_error(e.access_lost? ? "access_lost" : "not_sent", :bad_gateway)
      end
    end
  end
end
