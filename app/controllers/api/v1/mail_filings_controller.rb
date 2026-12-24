module Api
  module V1
    # An email's file, copied to the Bibliothèque or to a project.
    class MailFilingsController < MailBaseController
      before_action :require_screen!, only: :create
      before_action(only: :create) { render_error("impersonation_refused", :forbidden) if impersonating? }

      # GET /mail/filing-places
      def places = render(json: { places: filing.places })

      # POST /mail/attachments/:id/file {place}
      def create
        attachment = MailAttachment.where(mail_message_id: space.messages.select(:id)).includes(mail_message: :mailbox).find(params[:id])
        file = filing.file!(attachment, place: params[:place])
        render json: { file: { id: file.id, title: file.title } }, status: :created
      rescue MailFiling::Refused, Project::ReadOnlyAccess
        render_error("place_refused", :unprocessable_content)
      rescue MailFiling::TooLarge
        render_error("too_large", :unprocessable_content)
      rescue MailFiling::Gone
        render_error("attachment_gone", :not_found)
      rescue Mailboxes::ApiError
        render_error("gmail_unavailable", :bad_gateway)
      end

      private

      def filing = MailFiling.new(Current.user, current_hub)
    end
  end
end
