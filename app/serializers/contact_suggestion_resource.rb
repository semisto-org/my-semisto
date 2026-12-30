# A line of « À compléter ».
class ContactSuggestionResource
  def self.row(suggestion)
    { id: suggestion.id, kind: suggestion.kind, source: suggestion.source, evidence: suggestion.evidence, seen_on: suggestion.seen_on, details: suggestion.details, own: suggestion.mailbox_id.present?,
      contact: card(suggestion.contact), organisation: card(suggestion.organisation) }
  end

  def self.card(contact)
    contact && { id: contact.id, name: contact.display_name, email: contact.email, person: contact.person?, url: "/app/contacts/#{contact.id}" }
  end
  private_class_method :card
end
