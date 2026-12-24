# Leaving for Google's sign-in, to connect a mailbox: the address the screen then
# goes to. The nonce kept in the browser ties the way back to this one
# (`MailboxConnectionsController`).
module MailboxAuthorization
  NONCE_COOKIE = :mailbox_connection

  private

  def leave_for_google(mailbox: nil, personal: false)
    return render_error("google_not_configured", :unprocessable_content) unless Mailboxes::Config.available?

    nonce = SecureRandom.hex(16)
    cookies.signed[NONCE_COOKIE] = { value: nonce, httponly: true, same_site: :lax, secure: request.ssl?,
                                     expires: Mailboxes::Authorization::LIFETIME.from_now }
    render json: { url: Mailboxes::Authorization.url(user: Current.user, hub: current_hub, mailbox: mailbox, personal: personal, nonce: nonce,
                                                     redirect_uri: mailbox_callback_url) }
  end
end
