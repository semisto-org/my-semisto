module Api
  module V1
    class MailMessagesController < MailBaseController
      before_action :require_screen!, only: :files
      before_action(only: :files) { render_error("impersonation_refused", :forbidden) if impersonating? }
      before_action :set_message

      # One email with its body: an older one of a long conversation, being opened.
      def show
        render json: { message: MailMessageResource.new(@message, body: true).as_json }
      end

      # POST: its files, copied from Gmail to join the email that carries it to
      # someone else, as if one had attached them.
      def files
        copies = @message.mail_attachments.reject(&:inline).map do |file|
          bytes = Mailboxes::AttachmentFile.new(file).read
          return render_error("attachment_gone", :not_found) if bytes.nil?

          ApiDirectUpload.store!(bytes, user: Current.user, hub: current_hub, filename: file.filename, content_type: file.content_type)
        end
        render json: { files: copies.map { |b| { filename: b.filename.to_s, byte_size: b.byte_size, signed_id: b.signed_id } } }, status: :created
      rescue Mailboxes::ApiError
        render_error("gmail_unavailable", :bad_gateway)
      end

      private

      def set_message
        @message = space.messages.includes(:mail_attachments, :author).find(params[:id])
      end
    end
  end
end
