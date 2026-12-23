# When a person last read a conversation of the Mail space.
class MailRead < ApplicationRecord
  belongs_to :mail_conversation
  belongs_to :user
end
