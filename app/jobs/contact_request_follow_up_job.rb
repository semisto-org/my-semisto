# Once a day: the owner of an offer without news for 14 days (or whose
# postponed day has come) is told, once, to call or write (Michael, 2026-12-24).
# Nothing goes to the client.
class ContactRequestFollowUpJob < ApplicationJob
  queue_as :default

  def perform(day: Date.current)
    ContactRequest.to_follow_up(day).where(reminded_at: nil).where.not(owner_id: nil).includes(:owner, contact: :recording).find_each do |request|
      recording = request.contact.recording_for_spine
      recording&.notify!(kind: "follow_up", actor: nil, recipients: [ request.owner ],
                         push: { body: I18n.t("contact_requests.follow_up_push", title: request.title), path: "/app/contacts/follow-ups" })
      request.update_columns(reminded_at: Time.current)
    end
  end
end
