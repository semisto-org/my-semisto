# An email being read by a colleague before it leaves. `held`: it is the viewer's
# turn to write in it, and its files carry their `signed_id`.
class MailReviewResource
  def initialize(review, viewer:)
    @review = review
    @viewer = viewer
  end

  def as_json(*)
    r = @review
    held = r.held_by?(@viewer)
    {
      id: r.id, status: r.status, turn: r.turn, held: held, author: person(r.author), reviewer: person(r.reviewer), note: r.note, at: r.updated_at.iso8601,
      mailbox_id: r.mailbox.id, conversation_id: r.mail_conversation_id, to: r.to_people, cc: r.cc_people, bcc: r.bcc_people, subject: r.subject, body: r.body_text,
      before: r.corrected_from,
      files: r.files.map { |f| { filename: f.filename.to_s, byte_size: f.byte_size, signed_id: held ? f.blob.signed_id : nil } }
    }
  end

  private

  def person(user) = user && MailSpace.person(user)
end
