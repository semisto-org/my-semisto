# Back from Google: an admin signed in with a shared mailbox (the Mail space).
# The mailbox waits for a confirmation in the settings before a single email is
# copied; one being reconnected is in sync again at once.
class MailboxConnectionsController < ApplicationController
  SCREEN = "/app/hub/settings/mailboxes".freeze

  def callback
    cookie = Api::V1::HubSettings::MailboxesController::NONCE_COOKIE
    state = Mailboxes::Authorization.read_state(params[:state], nonce: cookies.signed[cookie])
    cookies.delete(cookie)
    hub = authorized_hub(state)
    return back(refused: "expired") if hub.nil?
    return back(refused: params[:error] == "access_denied" ? "cancelled" : google_refusal) if params[:code].blank?

    expected = hub.mailboxes.find_by(id: state["mailbox"]) if state["mailbox"]
    grant = Mailboxes::Authorization.exchange(params[:code], redirect_uri: mailbox_callback_url)
    mailbox = Mailbox.connect!(grant, hub: hub, user: Current.user, expected: expected)
    mailbox.pending? ? back(confirm: mailbox.id) : back(connected: mailbox.id)
  rescue Mailboxes::Authorization::Refused => e
    back(refused: e.reason)
  rescue Mailboxes::ApiError => e
    Rails.error.report(e, handled: true, context: { source: "mailboxes.callback" })
    back(refused: "google")
  end

  private

  # The admin who left for Google is the one who comes back, and still an admin.
  def authorized_hub(state)
    return if state.nil? || impersonating? || state["user"] != Current.user.id

    Current.user.memberships.find_by(hub_id: state["hub"], role: "admin")&.hub
  end

  # Google's own refusals that an administrator of the Workspace can lift.
  def google_refusal
    %w[admin_policy_enforced org_internal].include?(params[:error]) ? params[:error] : "google"
  end

  def back(**query) = redirect_to("#{SCREEN}?#{query.to_query}")
end
