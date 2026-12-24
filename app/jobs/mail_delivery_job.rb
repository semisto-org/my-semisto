# Sends an email written in the Mail space, once its author can no longer take it
# back. Retried only to file an email that HAS left: `Mailboxes::Sending` never
# sends one twice.
class MailDeliveryJob < ApplicationJob
  discard_on ActiveJob::DeserializationError
  retry_on Mailboxes::ApiError, wait: :polynomially_longer, attempts: 6 do |job, error|
    Rails.error.report(error, handled: true, context: { source: "MailDeliveryJob", delivery: job.arguments.first.id })
  end

  # A server that stopped half-way: what was leaving is in doubt, what was
  # waiting leaves now. And the emails whose hour has come. Every minute, with the sync.
  STUCK = 10.minutes
  LATE = 2.minutes

  def self.recover
    MailDelivery.where(status: "scheduled", send_at: ..Time.current).find_each(&:leave!)
    MailDelivery.where(status: "sending", updated_at: ..STUCK.ago).update_all(status: "failed", problem: "unsure", updated_at: Time.current)
    MailDelivery.where(status: "queued", send_at: ..LATE.ago).find_each { |delivery| perform_later(delivery) }
  end

  def perform(delivery) = Mailboxes::Sending.new(delivery).call
end
