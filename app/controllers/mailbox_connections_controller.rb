# Back from Google: an admin signed in with a shared mailbox, or someone with
# their own (the Mail space). A shared mailbox waits for a confirmation in the
# settings before a single email is copied; a personal one, or one being
# reconnected, is in sync at once.
class MailboxConnectionsController < ApplicationController
  SETTINGS = "/app/hub/settings/mailboxes".freeze
  SPACE = "/app/mail".freeze

  def callback
    cookie = MailboxAuthorization::NONCE_COOKIE
    state = Mailboxes::Authorization.read_state(params[:state], nonce: cookies.signed[cookie])
    cookies.delete(cookie)
    @personal = state.present? && state["personal"]
    hub = authorized_hub(state)
    return back(refused: "expired") if hub.nil?
    return back(refused: params[:error] == "access_denied" ? "cancelled" : google_refusal) if params[:code].blank?

    grant = Mailboxes::Authorization.exchange(params[:code], redirect_uri: mailbox_callback_url)
    @personal ? connect_personal(grant, hub) : connect_shared(grant, hub, state)
  rescue Mailboxes::Authorization::Refused => e
    back(refused: e.reason)
  rescue Mailboxes::ApiError => e
    Rails.error.report(e, handled: true, context: { source: "mailboxes.callback" })
    back(refused: "google")
  end

  private

  def connect_shared(grant, hub, state)
    expected = hub.mailboxes.find_by(id: state["mailbox"]) if state["mailbox"]
    mailbox = Mailbox.connect!(grant, hub: hub, user: Current.user, expected: expected)
    mailbox.pending? ? back(confirm: mailbox.id) : back(connected: mailbox.id)
  end

  def connect_personal(grant, hub)
    mailbox = Mailbox.connect_personal!(grant, hub: hub, user: Current.user)
    redirect_to "#{SPACE}/mailboxes/#{mailbox.id}?connected=1"
  end

  # The person who left for Google is the one who comes back, and still an admin,
  # or still in the Mail space for their own mailbox.
  def authorized_hub(state)
    return if state.nil? || impersonating? || state["user"] != Current.user.id

    hub = Current.user.memberships.find_by(hub_id: state["hub"], **(@personal ? {} : { role: "admin" }))&.hub
    hub if hub && (!@personal || Current.user.granted?("mail", hub: hub))
  end

  # Google's own refusals that an administrator of the Workspace can lift.
  def google_refusal
    %w[admin_policy_enforced org_internal].include?(params[:error]) ? params[:error] : "google"
  end

  def back(**query) = redirect_to("#{@personal ? SPACE : SETTINGS}?#{query.to_query}")
end
