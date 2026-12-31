# The network lists of the CRM (lot 3, 2026-12-24).
class ContactListResource
  def self.summary(list, count)
    { id: list.id, name: list.name, description: list.description, color: list.color, skills: list.skills, count: count, url: "/app/contacts/lists/#{list.id}" }
  end

  # One member of a list, on its card and on the map: the commune, never the address.
  def self.entry(entry, point:, from: nil)
    c = entry.contact
    org = c.person? ? c.links_as_person.min_by(&:id) : nil
    {
      id: entry.id, skills: entry.skills, note: entry.note,
      contact: { id: c.id, name: c.display_name, url: "/app/contacts/#{c.id}", person: c.person? },
      organisation: org && { id: org.organisation.id, name: org.organisation.display_name, role: org.role },
      city: ContactPlace.city(c) && CommunePosition.municipality_of(ContactPlace.city(c)),
      province: ContactPlace.province(c),
      point: point, km: ContactPlace.km(from, point)
    }
  end
end
