module Api
  module V1
    module HubSettings
      # The shared mailboxes of the Mail space, for the hub's admins. Gestures of
      # the screen only: connecting a mailbox goes through Google's sign-in, and
      # none of this is done in someone else's name.
      class MailboxesController < BaseController
        NONCE_COOKIE = :mailbox_connection

        before_action :require_screen!
        before_action :refuse_impersonation!
        before_action :set_mailbox, only: %i[update confirm disconnect destroy]

        # POST /hub_settings/mailboxes/authorization {mailbox_id?} : the address of
        # Google's sign-in, where the screen then goes.
        def authorization
          return render_error("google_not_configured", :unprocessable_content) unless Mailboxes::Config.available?

          mailbox = current_hub.mailboxes.find(params[:mailbox_id]) if params[:mailbox_id].present?
          nonce = SecureRandom.hex(16)
          cookies.signed[NONCE_COOKIE] = { value: nonce, httponly: true, same_site: :lax, secure: request.ssl?,
                                           expires: Mailboxes::Authorization::LIFETIME.from_now }
          render json: { url: Mailboxes::Authorization.url(user: Current.user, hub: current_hub, mailbox: mailbox, nonce: nonce,
                                                           redirect_uri: mailbox_callback_url) }
        end

        def confirm
          return render_error("already_confirmed", :unprocessable_content) unless @mailbox.pending?

          @mailbox.confirm!(name: params.require(:name), color: params.require(:color))
          render_mailbox
        end

        def update
          @mailbox.update!(params.permit(:name, :color))
          render_mailbox
        end

        def disconnect
          return render_error("not_connected", :unprocessable_content) unless @mailbox.active? || @mailbox.access_lost?

          @mailbox.disconnect!
          render_mailbox
        end

        # Erases our copy; nothing changes in Gmail. A connected mailbox is
        # disconnected first, so nobody erases one by surprise.
        def destroy
          return render_error("still_connected", :unprocessable_content) if @mailbox.active? || @mailbox.access_lost?

          @mailbox.destroy!
          head :no_content
        end

        private

        def set_mailbox
          @mailbox = current_hub.mailboxes.find(params[:id])
        end

        def render_mailbox = render(json: { mailbox: HubMailboxes.mailbox(@mailbox) })

        def refuse_impersonation!
          render_error("impersonation_refused", :forbidden) if !performed? && impersonating?
        end
      end
    end
  end
end
