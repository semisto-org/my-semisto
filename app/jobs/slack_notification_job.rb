require "net/http"
require "uri"

# ISC-268 — notification Slack d'un dépôt de documents My Semisto (canal legacy
# #ping-formations, via webhook entrant). EXACTEMENT une notification par dépôt
# (multi-fichiers = un seul message). Isolée de la transaction (enfilée en
# after-commit par le service de dépôt), best-effort : timeouts courts, 3 essais
# réseau puis abandon SILENCIEUX (un webhook lent ne casse jamais un upload).
#
# No-op si `ENV["SLACK_WEBHOOK_URL"]` est absent OU en environnement de test (on
# n'appelle jamais Slack depuis la suite).
class SlackNotificationJob < ApplicationJob
  queue_as :default

  NETWORK_ERRORS = [
    Net::OpenTimeout, Net::ReadTimeout, Timeout::Error,
    Errno::ECONNREFUSED, Errno::ECONNRESET, Errno::EHOSTUNREACH, SocketError
  ].freeze

  # 3 essais réseau, puis on renonce en silence (log d'avertissement seulement).
  retry_on(*NETWORK_ERRORS, attempts: 3, wait: :polynomially_longer) do |_job, error|
    Rails.logger.warn("[SlackNotificationJob] abandon après 3 essais : #{error.class}")
  end

  def perform(text)
    webhook = ENV["SLACK_WEBHOOK_URL"].to_s
    return if webhook.blank? || Rails.env.test?

    uri = URI.parse(webhook)
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = uri.scheme == "https"
    http.open_timeout = 3
    http.read_timeout = 5

    request = Net::HTTP::Post.new(uri.request_uri, "Content-Type" => "application/json")
    request.body = { text: text }.to_json
    http.request(request)
  end
end
