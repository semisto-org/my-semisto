# A comment under an email. `mine`: the reader wrote it, and may correct it.
class MailCommentResource
  def initialize(comment, viewer:)
    @comment = comment
    @viewer = viewer
  end

  def as_json(*)
    c = @comment
    { id: c.id, body: c.body, at: c.created_at.iso8601, edited: c.edited_at.present?, mine: c.creator_id == @viewer.id, author: c.creator && MailSpace.person(c.creator) }
  end
end
