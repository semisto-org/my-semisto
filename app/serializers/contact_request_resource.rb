# The requests of the CRM (lot 2, 2026-12-24): a row of the list and of the
# columns, the drawer, « À relancer ».
class ContactRequestResource
  def self.person(user) = user && ContactRelationshipResource.person(user)

  def self.pole(pole) = pole && { id: pole.id, key: pole.canonical_key, label: pole.label }

  def self.organisation(contact)
    return nil unless contact.person?

    link = contact.links_as_person.min_by(&:id)
    link && { id: link.organisation.id, name: link.organisation.display_name, role: link.role }
  end

  def self.row(request, viewer:, day: Date.current)
    c = request.contact
    {
      id: request.id, title: request.title, status: request.status, origin: request.origin,
      pole: pole(request.pole), amount_cents: request.amount_cents,
      contact: { id: c.id, name: c.display_name, url: "/app/contacts/#{c.id}", person: c.person? },
      organisation: organisation(c),
      owner: person(request.owner), interested: request.interested_users.map { |u| person(u) },
      interested_by_me: request.interested_users.include?(viewer),
      offer_sent_at: request.offer_sent_at&.iso8601, follow_up_on: request.follow_up_on&.iso8601,
      follow_up_due: request.follow_up_due?(day), days_without_news: request.status == "offer_sent" ? request.days_without_news(day) : nil,
      reminded_at: request.reminded_at&.iso8601, loss_reason: request.loss_reason,
      created_at: request.created_at.iso8601, closed_at: request.closed_at&.iso8601
    }
  end

  # The drawer: the row, and the last exchanges with the person.
  def self.detail(request, viewer:)
    exchanges = request.contact.interactions.chronological.includes(:author, :rich_text_body).limit(5).map do |i|
      { id: i.id, kind: i.kind, at: i.occurred_at.iso8601, author: person(i.author), text: i.body.to_plain_text.squish.truncate(180) }
    end
    row(request, viewer: viewer).merge(exchanges: exchanges)
  end

  def self.preload(scope) = scope.includes(:pole, :owner, :interested_users, contact: { links_as_person: :organisation })
end
