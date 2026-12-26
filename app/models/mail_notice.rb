# A notification about a conversation of the Mail space: it was given to me,
# someone called me or commented, a new email came in what is mine or in my own
# mailbox, the day I had chosen has come, what I had planned to send has not left, a colleague asks me
# to read an email, has read mine or sent it. The rest arrives in silence: a shared
# mailbox receives too much to announce it all.
#
# A new email being read (`MailReview`) has no conversation yet: it stands for it.
#
# Same rules as `Recording#notify!` (the person's choices, « Chut… », quiet
# hours), plus two: only those who have the Mail lens, and one line per
# conversation and kind, the latest.
module MailNotice
  KINDS = %w[assignment mention comment mail_message mail_received mail_reminder mail_unsent mail_review mail_reviewed mail_review_sent].freeze

  # An email read by a colleague before it leaves: the line says what happens to it.
  READING = %w[mail_review mail_reviewed mail_review_sent].freeze

  # Asks something of me, even when I have it on screen.
  DIRECT = %w[assignment mail_review mail_reviewed].freeze

  # Born of a comment: the link leads to it.
  SAID = %w[mention comment].freeze

  module_function

  # `place`: a conversation, or a review.
  def tell(place, kind:, to:, actor: nil)
    hub = place.mailbox.hub
    # Whoever has it on screen sees it there.
    present = kind.in?(DIRECT) || place.is_a?(MailReview) ? [] : place.presences.alive.pluck(:user_id)
    (Array(to).uniq - [ actor ]).each do |user|
      next if present.include?(user.id) || user.ai? || !user.granted?("mail", hub: hub)
      next if (actor && user.mutes?(actor)) || !user.allows_kind_in_scope?(kind) || !user.notifies_kind?(kind)

      place.notifications.where(recipient: user, kind: kind).delete_all
      notification = place.notifications.create!(recipient: user, actor: actor, hub: hub, kind: kind)
      push(notification)
    end
  end

  # Opened: nothing left to say. Returns how many lines went away.
  def seen!(place, user)
    count = place.notifications.unread.where(recipient: user).update_all(read_at: Time.current)
    Notification.broadcast_count_to(user, place.mailbox.hub) if count.positive?
    count
  end

  # No longer mine: the line that gave it to me has lost its meaning.
  def withdraw!(place, user, kinds: %w[assignment mail_message mail_reminder])
    place.notifications.unread.where(recipient: user, kind: kinds).delete_all
  end

  def push(notification)
    user = notification.recipient
    return if !user.web_push_enabled? || user.in_quiet_hours? || user.notifications_silenced?

    who = notification.actor&.display_name
    who ||= notification.mail_conversation&.then { |c| c.correspondent_name.presence || c.correspondent_email } if notification.kind == "mail_received"
    lead = notification.kind.in?(READING) ? [ who, I18n.t("notifications.kinds.#{notification.kind}") ].compact.join(" ") : who || I18n.t("notifications.push.#{notification.kind}")
    WebPushService.deliver(user: user, title: I18n.t("app.name"), body: [ lead, notification.title ].compact_blank.join(" · "),
                           path: door_path(notification))
  end

  # Through the door that first enters the right hub.
  def door_path(notification)
    return "/ouvrir/mail-review/#{notification.mail_review_id}" if notification.mail_review_id

    "/ouvrir/mail/#{notification.mail_conversation_id}#{'?to=comments' if notification.kind.in?(SAID)}"
  end

  def review_path(review) = "/app/mail/reviews/#{review.id}"
  def draft_path(draft) = "/app/mail/drafts/#{draft.id}"
  def screen_path(conversation, comments: false) = "/app/mail/conversations/#{conversation.id}#{'#comments' if comments}"
end
