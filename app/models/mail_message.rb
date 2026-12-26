# One email of a conversation, received or sent. The original stays in Gmail;
# this copy is what the team reads and searches.
class MailMessage < ApplicationRecord
  belongs_to :mailbox
  belongs_to :mail_conversation
  belongs_to :author, class_name: "User", optional: true
  # The email it carried to someone else.
  belongs_to :forwards, class_name: "MailMessage", optional: true
  has_many :mail_attachments, dependent: :delete_all
  # The meetings it is the latest email about. They outlive it.
  has_many :invitations, class_name: "MailInvitation", dependent: :nullify

  # The pictures its text shows itself, by Content-ID.
  def pictures = mail_attachments.select { |a| a.inline && a.content_id.present? }.index_by(&:content_id)

  scope :visible, -> { where(hidden: false) }

  # Words, without accents or case, for the search index.
  SEARCH_WORDS_MAX = 10_000

  def self.search_words(*texts)
    ActiveSupport::Inflector.transliterate(texts.flatten.compact.join(" ").unicode_normalize(:nfc), "")
                            .downcase.scan(/[a-z0-9]+/).uniq.reject { |word| word.length > 60 }.first(SEARCH_WORDS_MAX)
  end
end
