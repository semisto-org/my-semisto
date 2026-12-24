# A draft of the Mail space, for whoever opens its mailbox: anyone of them may go
# on writing it, so its files carry their `signed_id`.
class MailDraftResource
  def initialize(draft, base_url: nil)
    @draft = draft
    @base_url = base_url
  end

  def as_json(*)
    d = @draft
    {
      id: d.id, source: d.source, version: d.version, gmail_only: d.gmail_only, author: d.author && MailSpace.person(d.author), at: d.updated_at.iso8601,
      mailbox_id: d.mailbox.id, conversation_id: d.mail_conversation_id, to: d.to_people, cc: d.cc_people, bcc: d.bcc_people, subject: d.subject, body: d.body_text,
      files: d.files.map { |f| { filename: f.filename.to_s, byte_size: f.byte_size, signed_id: f.blob.signed_id } },
      # Where a person reads it: Claude gives this link.
      url: "#{@base_url}#{MailNotice.draft_path(d)}"
    }
  end
end
