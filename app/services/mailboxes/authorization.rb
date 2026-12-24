module Mailboxes
  # « Se connecter avec Google », from the hub settings (a shared mailbox) or the
  # Mail space (one's own), and the way back.
  #
  # The state sent to Google is signed and expires: it names the person, the hub,
  # whether the mailbox is personal and, when one is being reconnected, which. It is tied to the
  # browser by a nonce kept in a cookie, so a link made by someone else is
  # worthless.
  module Authorization
    LIFETIME = 15.minutes

    Grant = Data.define(:email_address, :refresh_token, :history_id, :threads_total)

    # What went wrong, as a code the settings screen puts into words.
    class Refused < Error
      attr_reader :reason

      def initialize(reason)
        @reason = reason
        super(reason)
      end
    end

    module_function

    def url(user:, hub:, nonce:, redirect_uri:, mailbox: nil, personal: false)
      raise NotConfigured, "GOOGLE_MAIL_CLIENT_ID" unless Config.available?

      query = {
        client_id: Config.client_id, redirect_uri: redirect_uri, response_type: "code", scope: Config::SCOPE,
        # A lasting token, and Google always shows which account is being connected.
        access_type: "offline", prompt: "consent select_account", login_hint: mailbox&.email_address,
        state: verifier.generate({ "user" => user.id, "hub" => hub.id, "mailbox" => mailbox&.id, "personal" => personal, "nonce" => nonce }, expires_in: LIFETIME)
      }
      "#{Config::AUTHORIZE_URL}?#{query.compact.to_query}"
    end

    def read_state(state, nonce:)
      data = verifier.verified(state.to_s)
      return nil if data.nil? || nonce.blank?

      data if ActiveSupport::SecurityUtils.secure_compare(data["nonce"].to_s, nonce.to_s)
    end

    # Trades the code for the mailbox's token, and asks Gmail whose it is: the
    # address comes from Google, never from what someone typed.
    def exchange(code, redirect_uri:)
      answer = Mailboxes.http.post_form(Config::TOKEN_URL, "grant_type" => "authorization_code", "code" => code,
                                                           "client_id" => Config.client_id, "client_secret" => Config.client_secret,
                                                           "redirect_uri" => redirect_uri)
      raise Refused, "scope_missing" unless answer["scope"].to_s.split.include?(Config::SCOPE)
      raise Refused, "token_missing" if answer["refresh_token"].blank? || answer["access_token"].blank?

      profile = Mailboxes.http.get("#{Config::API_URL}/profile", bearer: answer["access_token"])
      Grant.new(email_address: profile.fetch("emailAddress").downcase, refresh_token: answer["refresh_token"],
                history_id: profile["historyId"].to_s, threads_total: profile["threadsTotal"])
    end

    def verifier = Rails.application.message_verifier("mailboxes/authorization")
  end
end
