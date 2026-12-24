# Nova writes the summary someone is waiting for on the card: one try, then the
# person decides.
class ContactNovaSummaryJob < ApplicationJob
  discard_on ActiveJob::DeserializationError

  def perform(summary)
    return unless summary.status == "working"

    ContactNova.new(summary).call
  rescue StandardError => e
    ContactNovaSummary.where(id: summary.id, status: "working").update_all(status: "failed", updated_at: Time.current)
    Rails.error.report(e, handled: true, context: { source: "ContactNovaSummaryJob" })
  end
end
