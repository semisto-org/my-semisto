# Nova writes the draft someone is waiting for on the screen: one try, then the
# person decides.
class MailNovaDraftJob < ApplicationJob
  discard_on ActiveJob::DeserializationError

  def perform(draft)
    return unless draft.status == "working"

    MailNova::Drafting.new(draft).call
  rescue StandardError => e
    MailNovaDraft.where(id: draft.id, status: "working").update_all(status: "failed", updated_at: Time.current)
    Rails.error.report(e, handled: true, context: { source: "MailNovaDraftJob" })
  end
end
