# An email on its way, or stopped, as the Mail space shows it. `files` carry a
# `signed_id` for their author only, to put them back in the editor.
class MailDeliveryResource
  def initialize(delivery, viewer:)
    @delivery = delivery
    @viewer = viewer
  end

  def as_json(*)
    d = @delivery
    mine = d.author_id == @viewer.id
    {
      id: d.id, status: d.status, problem: d.problem, mine: mine, author: d.author && MailSpace.person(d.author),
      mailbox_id: d.mailbox_id, conversation_id: d.mail_conversation_id, to: d.to_people, cc: d.cc_people, bcc: d.bcc_people, subject: d.subject, body: d.body_text,
      # Where it returns when it is taken back.
      review: d.mail_review && { id: d.mail_review_id, turn: d.mail_review.turn },
      draft: d.mail_draft && { id: d.mail_draft_id, version: d.mail_draft.version },
      forward: d.forwards && { message_id: d.forwards_id, conversation_id: d.forwards.mail_conversation_id },
      then: d.then_status, waiting_until: d.waiting_until&.iso8601, send_at: d.send_at.iso8601(3),
      files: d.files.map { |f| { filename: f.filename.to_s, byte_size: f.byte_size, signed_id: mine ? f.blob.signed_id : nil } }
    }
  end
end
