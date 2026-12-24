module Api
  module V1
    # « Réponses types »: the texts a mailbox reuses.
    class MailTemplatesController < MailBaseController
      before_action :require_screen!, except: :index
      before_action(except: :index) { render_error("impersonation_refused", :forbidden) if impersonating? }
      before_action :set_template, only: %i[update destroy]

      # GET /mail/mailboxes/:mailbox_id/templates
      def index
        render json: { templates: mailbox.templates.by_name.map(&:as_entry) }
      end

      def create = save(mailbox.templates.new, :created)
      def update = save(@template, :ok)

      def destroy
        @template.destroy!
        head :no_content
      end

      private

      def mailbox = space.open_mailboxes.find(params[:mailbox_id])

      def set_template
        @template = MailTemplate.where(mailbox_id: space.open_mailboxes.select(:id)).find(params[:id])
      end

      def save(template, status)
        template.assign_attributes(params.permit(:name, :body))
        return render_error("invalid_template", :unprocessable_content) unless template.save

        render json: { template: template.as_entry }, status: status
      end
    end
  end
end
