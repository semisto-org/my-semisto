class InboxForward < ApplicationRecord
  include Recordable
  has_rich_text :body
  has_many_attached :attachments

  # The person credited with bringing this email into the project — the
  # forward's creator on the spine (a hub User, or the Nova system actor when
  # the sender matched nobody).
  def forwarded_by = recording&.creator
end
