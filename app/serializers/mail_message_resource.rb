# One email of a conversation, for the Mail space. `body` is left out (nil) for
# the older ones: the screen asks for it when someone opens them.
class MailMessageResource
  EXCERPT = 200

  # `plain`: its text alone.
  def initialize(message, body:, plain: false)
    @message = message
    @body = body
    @plain = plain
  end

  def as_json(*)
    files = @plain ? [] : @message.mail_attachments.reject(&:inline)
    {
      id: @message.id, outgoing: @message.outgoing, at: @message.sent_at.iso8601,
      from: { name: @message.from_name, email: @message.from_email }, to: @message.to_people, cc: @message.cc_people, bcc: @message.bcc_people,
      author: @message.author && MailSpace.person(@message.author),
      excerpt: text_body.text.squish.truncate(EXCERPT),
      attachments: files.map { |f| { id: f.id, filename: f.filename, content_type: f.content_type, byte_size: f.byte_size, url: url(f) } },
      invitations: @plain ? [] : @message.invitations.sort_by(&:starts_at).map { |i| MailInvitationResource.new(i).as_json },
      body: @body ? body : nil
    }
  end

  private

  def text_body = @text_body ||= Mailboxes::TextBody.new(@message.body_text)
  def url(file) = "/api/v1/mail/attachments/#{file.id}"

  # The formatted version when there is one, the plain text otherwise.
  def body
    html = !@plain && @message.body_html.presence && Mailboxes::HtmlBody.new(@message.body_html, attachment_url: ->(id) { pictures[id]&.then { |f| url(f) } }).to_s
    html ? { html: html } : { text: text_body.text, quoted: text_body.quoted }
  end

  def pictures = @pictures ||= @message.mail_attachments.select(&:content_id).index_by(&:content_id)
end
