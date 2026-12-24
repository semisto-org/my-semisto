# A comment under an email. `mine`: the reader wrote it, and may correct it;
# `nova`: she wrote it, and is still `thinking` until her answer comes.
class MailCommentResource
  def initialize(comment, viewer:)
    @comment = comment
    @viewer = viewer
  end

  def as_json(*)
    c = @comment
    { id: c.id, body: body, at: c.created_at.iso8601, edited: c.edited_at.present?, mine: c.creator_id == @viewer.id,
      nova: c.creator&.ai? || false, thinking: c.thinking?, author: c.creator && MailSpace.person(c.creator) }
  end

  private

  # A place she never came to fill.
  def body = @comment.thinking_since && !@comment.thinking? ? I18n.t("mail_nova.failed") : @comment.body
end
