# Where a contact is, as far as the network map is concerned (CRM lot 3): their
# commune, never their address. A person without a city takes the one of their
# first organisation. The point is the one of `CommunePosition` (already
# geocoded, rounded to the commune); a page never geocodes.
module ContactPlace
  # Belgian provinces by postal code.
  PROVINCES = [
    [ 1000..1299, "Bruxelles" ], [ 1300..1499, "Brabant wallon" ], [ 1500..1999, "Brabant flamand" ],
    [ 2000..2999, "Anvers" ], [ 3000..3499, "Brabant flamand" ], [ 3500..3999, "Limbourg" ],
    [ 4000..4999, "Liège" ], [ 5000..5999, "Namur" ], [ 6000..6599, "Hainaut" ],
    [ 6600..6999, "Luxembourg" ], [ 7000..7999, "Hainaut" ], [ 8000..8999, "Flandre occidentale" ],
    [ 9000..9999, "Flandre orientale" ]
  ].freeze
  BELGIUM = [ "", "be", "belgique", "belgium", "belgie", "belgien" ].freeze

  module_function

  # The contact that carries the address: the contact itself, or the first
  # organisation of a person without a city.
  def holder(contact)
    return contact if contact.city.present? || !contact.person?

    contact.links_as_person.min_by(&:id)&.organisation || contact
  end

  def city(contact) = holder(contact).city.presence

  def province(contact)
    h = holder(contact)
    return nil unless BELGIUM.include?(I18n.transliterate(h.country.to_s).downcase.strip)

    code = h.postal_code.to_s[/\d{4}/]&.to_i
    code && PROVINCES.find { |range, _| range.cover?(code) }&.last
  end

  # { contact_id => [lat, lng] } in one query.
  def points(contacts)
    cities = contacts.to_h { |c| [ c.id, city(c) ] }
    known = CommunePosition.points_for_cities(cities.values.compact)
    cities.each_with_object({}) do |(id, c), out|
      point = c && known[CommunePosition.key_for_city(c)]
      out[id] = point if point
    end
  end

  # As the crow flies, in km.
  def km(a, b)
    return nil unless a && b

    rad = ->(d) { d * Math::PI / 180 }
    dlat = rad.(b[0] - a[0])
    dlng = rad.(b[1] - a[1])
    h = Math.sin(dlat / 2)**2 + Math.cos(rad.(a[0])) * Math.cos(rad.(b[0])) * Math.sin(dlng / 2)**2
    (6371 * 2 * Math.atan2(Math.sqrt(h), Math.sqrt(1 - h))).round
  end
end
