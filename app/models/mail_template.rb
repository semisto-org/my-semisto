# A text a mailbox sends again and again. Whoever opens the mailbox uses it,
# writes it and corrects it.
class MailTemplate < ApplicationRecord
  # Becomes the first name of the person one writes to, in the editor.
  FIRST_NAME = "{prénom}".freeze
  NAME_MAX = 80
  BODY_MAX = 10_000

  belongs_to :mailbox

  normalizes :name, with: ->(value) { value.to_s.squish }
  normalizes :body, with: ->(value) { value.to_s.strip }

  validates :name, presence: true, length: { maximum: NAME_MAX }
  validates :body, presence: true, length: { maximum: BODY_MAX }

  scope :by_name, -> { order(Arel.sql("lower(unaccent(mail_templates.name))"), :id) }

  def as_entry = { id: id, name: name, body: body }
end
