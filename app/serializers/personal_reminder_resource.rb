class PersonalReminderResource
  include Alba::Resource

  root_key :personal_reminder, :personal_reminders

  attributes :id, :title, :due_on, :completed_at, :created_at, :updated_at
  attribute(:completed) { |r| r.completed? }
  # Les détails (2026-12-16) : le rendu assaini pour la lecture, et la source
  # avec ses pièces jointes pour l'éditeur (`RichBodyWithAttachments`).
  attribute(:notes_html) { |r| r.notes? ? PersonalReminderResource.html(r.notes) : nil }
  attribute(:notes_source_html) { |r| r.notes? ? RichBodyWithAttachments.source_html(r.notes) : "" }
  attribute(:saved_message_id) { |r| r.saved_message&.id }

  def self.html(rich_text)
    fragment = Nokogiri::HTML5.fragment(rich_text.to_s)
    fragment.css("h1").each { _1.name = "h2" }
    fragment.to_html
  end
end
