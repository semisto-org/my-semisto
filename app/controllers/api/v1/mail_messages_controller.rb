module Api
  module V1
    # One email with its body: an older one of a long conversation, being opened.
    class MailMessagesController < MailBaseController
      def show
        message = space.messages.includes(:mail_attachments, :author).find(params[:id])
        render json: { message: MailMessageResource.new(message, body: true).as_json }
      end
    end
  end
end
