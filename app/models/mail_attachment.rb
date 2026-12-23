# A file sent with an email. Only its description is kept: the file stays in
# Gmail and is fetched when someone opens it.
class MailAttachment < ApplicationRecord
  belongs_to :mail_message
end
