module Api
  module V1
    # The file itself, fetched from Gmail when someone opens it.
    class MailAttachmentsController < MailBaseController
      # What a browser shows safely; anything else is downloaded.
      SHOWN = %w[application/pdf image/png image/jpeg image/gif image/webp].freeze

      def show
        attachment = MailAttachment.where(mail_message_id: space.messages_with_files.select(:id)).includes(mail_message: :mailbox).find(params[:id])
        bytes = Mailboxes::AttachmentFile.new(attachment).read
        return render_error("attachment_gone", :not_found) if bytes.nil?

        type = attachment.content_type.to_s.downcase
        shown = SHOWN.include?(type) && params[:download].blank?
        expires_in 1.day
        # Opened alone, the file still runs nothing on our address.
        response.headers["Content-Security-Policy"] = "sandbox; default-src 'none'; img-src 'self'; style-src 'unsafe-inline'" unless type == "application/pdf"
        response.headers["X-Content-Type-Options"] = "nosniff"
        send_data bytes, filename: attachment.filename, type: shown ? type : "application/octet-stream", disposition: shown ? "inline" : "attachment"
      rescue Mailboxes::ApiError
        render_error("gmail_unavailable", :bad_gateway)
      end
    end
  end
end
