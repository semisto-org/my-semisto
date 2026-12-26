# The Mail space's link with Gmail (Michael, 2026-12-23).
#
# Each shared mailbox is connected from the hub settings by signing in to Google
# with that very mailbox. One OAuth refresh token per mailbox, encrypted in the
# database: adding a mailbox needs no server setting and nothing in the Google
# Cloud console. No domain-wide delegation, for the reason given in
# `GoogleMeet::Config`: it would be a pass to every @semisto.org mailbox.
#
#   GOOGLE_MAIL_CLIENT_ID       a « Web application » OAuth client (the one of
#   GOOGLE_MAIL_CLIENT_SECRET   Meet and Agenda is a « Desktop » one, it cannot
#                               send people back to a web page)
#
# Gmail is asked for changes every minute, and every few seconds while someone
# has the Mail space open. No push notification: that would need a public
# webhook and a second Google service, to save a few seconds.
module Mailboxes
  class Error < StandardError
    def initialize(message = nil)
      message.nil? ? super() : super(Config.redact(message))
    end
  end

  class NotConfigured < Error; end

  # Google refused or did not answer. `code` is Google's own slug.
  class ApiError < Error
    attr_reader :code, :http_status

    def initialize(message = nil, code: nil, http_status: nil)
      @code = code
      @http_status = http_status
      super(message)
    end

    def not_found? = http_status == 404
    # Too much asked for in too little time. Each call made before `retry_at`
    # starts Google's wait again from the beginning.
    def slow_down? = http_status == 429 || (http_status == 403 && code.to_s.match?(/LimitExceeded|quotaExceeded|RESOURCE_EXHAUSTED/i))
    def retry_at = message[/Retry after (\S+Z)/, 1]&.then { |time| Time.zone.parse(time) }
    def access_lost? = code == "invalid_grant" || http_status == 401
    # Asking again would change nothing.
    def final? = access_lost? || [ 400, 404, 413 ].include?(http_status)
  end

  module Config
    AUTHORIZE_URL = "https://accounts.google.com/o/oauth2/v2/auth".freeze
    TOKEN_URL = "https://oauth2.googleapis.com/token".freeze
    API_URL = "https://gmail.googleapis.com/gmail/v1/users/me".freeze
    UPLOAD_URL = "https://gmail.googleapis.com/upload/gmail/v1/users/me".freeze
    # Read, send, archive, move to trash. Never delete for good.
    SCOPE = "https://www.googleapis.com/auth/gmail.modify".freeze

    module_function

    def client_id = ENV["GOOGLE_MAIL_CLIENT_ID"].presence
    def client_secret = ENV["GOOGLE_MAIL_CLIENT_SECRET"].presence
    def available? = client_id.present? && client_secret.present?

    def redact(text)
      client_secret ? text.to_s.gsub(client_secret, "[redacted]") : text.to_s
    end
  end

  # Refresh tokens are encrypted with a key derived from the app's secret.
  module Vault
    module_function

    def encrypt(value) = value.presence && encryptor.encrypt_and_sign(value)

    def decrypt(value)
      value.presence && encryptor.decrypt_and_verify(value)
    rescue ActiveSupport::MessageEncryptor::InvalidMessage
      nil
    end

    def encryptor
      @encryptor ||= ActiveSupport::MessageEncryptor.new(
        Rails.application.key_generator.generate_key("mailboxes/refresh_token", ActiveSupport::MessageEncryptor.key_len),
        cipher: "aes-256-gcm"
      )
    end
  end

  # The pipe to Google, replaced by a double in tests: no test ever calls Google.
  mattr_accessor :transport, default: nil
  def self.http = transport || Transport.new
end
