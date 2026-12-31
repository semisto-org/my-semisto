module Api
  module V1
    # Who writes to us, and their card in the hub's contacts. Reading or writing a
    # card takes the Contacts lens, besides the Mail one.
    class MailContactsController < MailBaseController
      before_action :require_screen!, :refuse_impersonation!, only: %i[create add_email]
      before_action :require_contacts!, except: :show

      # GET /mail/correspondent?email=&except=
      def show
        return render_error("invalid_email", :unprocessable_content) if params[:email].blank?

        render json: { correspondent: MailCorrespondent.new(params[:email], space: space, hub: current_hub, projects: accessible_projects,
                                                            contacts: lens?(:contacto), academy: lens?(:academio), except: params[:except].presence).as_json }
      end

      # GET /mail/messages/:id/contact-draft
      def draft
        render json: { contact_draft: contacts.draft(space.messages.find(params[:id])) }
      end

      # POST /mail/contacts {first_name?, last_name?, email, organisation?, phone?, city?}
      def create
        fields = %i[first_name last_name email organisation phone city].index_with { |k| params[k].to_s.squish }
        return render_error("name_missing", :unprocessable_content) if fields.values_at(:first_name, :last_name, :organisation).all?(&:blank?)
        return render_error("invalid_email", :unprocessable_content) unless fields[:email].match?(URI::MailTo::EMAIL_REGEXP)

        saved(:created) { contacts.create!(**fields) }
      end

      # POST /mail/contacts/:id/emails {email}
      def add_email
        contact = current_hub.contacts.find(params[:id])
        saved(:ok) { contacts.add_email!(contact, params.require(:email)) }
      end

      private

      def contacts = MailContacts.new(current_hub)
      def lens?(name) = @current_api_token.scope?(name, Current.hub)
      def require_contacts! = require_scope!(:contacto)

      def refuse_impersonation!
        render_error("impersonation_refused", :forbidden) if !performed? && impersonating?
      end

      def saved(status)
        contact = yield
        render json: { contact: { id: contact.id, name: contact.civil_name } }, status: status
      rescue ActiveRecord::RecordInvalid => e
        taken = e.record.errors.details[:email]&.any? { |d| %i[taken taken_in_hub].include?(d[:error]) }
        render_error(taken ? "email_taken" : "invalid", :unprocessable_content, messages: e.record.errors.full_messages)
      end
    end
  end
end
