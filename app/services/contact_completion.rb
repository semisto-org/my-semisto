# What is missing on the cards of a hub and that My Semisto already knows
# (Michael, 2026-12-30: « que les personnes soient bien liées à leur organisation
# dans le CRM »): the domain of an address, the registrations, and the signatures
# of the emails received in the SHARED mailboxes.
#
# With `own_mailbox`, it reads that personal mailbox instead, because its owner
# asked: what it finds is shown to them alone, and the nightly job never does it.
#
# It writes nothing on a card: it proposes (`ContactSuggestion`), a person decides.
class ContactCompletion
  PUBLIC_DOMAINS = %w[
    gmail.com googlemail.com hotmail.com hotmail.be hotmail.fr outlook.com outlook.be outlook.fr live.com live.be live.fr msn.com
    yahoo.com yahoo.fr yahoo.be ymail.com icloud.com me.com mac.com aol.com gmx.com gmx.net gmx.fr mail.com protonmail.com
    proton.me pm.me tutanota.com skynet.be proximus.be telenet.be voo.be brutele.be scarlet.be base.be belgacom.net swing.be
    tvcablenet.be orange.fr wanadoo.fr free.fr laposte.net sfr.fr neuf.fr bbox.fr numericable.fr ziggo.nl kpnmail.nl pt.lu
    posteo.net posteo.de riseup.net mailo.com zaclys.net ik.me infomaniak.com web.de t-online.de libero.it bluewin.ch
  ].to_set.freeze
  # hotmail.de, yahoo.it, aol.fr…, and those that only forward.
  PROVIDERS = /\A(gmail|hotmail|outlook|live|yahoo|gmx|aol|msn)\.[a-z.]+\z|\A(lilo\.org|passmail\.net|duck\.com|privaterelay\.appleid\.com)\z/
  COUNTRIES = { "belgique" => "BE", "belgie" => "BE", "belgium" => "BE", "france" => "FR", "luxembourg" => "LU", "suisse" => "CH", "pays-bas" => "NL", "allemagne" => "DE" }.freeze
  MESSAGES = 3 # the last emails read per person
  NEWCOMERS = 300
  OWN_NEWCOMERS = 1000

  def self.domain_of(email)
    domain = email.to_s.downcase[/@([^@\s]+)\z/, 1]
    domain unless domain.nil? || PUBLIC_DOMAINS.include?(domain) || domain.match?(PROVIDERS)
  end

  def initialize(hub, own_mailbox: nil)
    @hub = hub
    @own_mailbox = own_mailbox
  end

  # Reads everything again. What was decided stays decided; what is no longer
  # missing leaves the list.
  def refresh!
    found = (organisations + names + phones + places + newcomers).index_by { _1[:key] }
    found = beyond_the_shared(found) if @own_mailbox
    ContactSuggestion.transaction do
      # One reading at a time: the nightly one and a click may meet.
      @hub.lock!
      known = suggestions.index_by(&:key)
      suggestions.pending.where.not(key: found.keys).delete_all
      found.each do |key, row|
        suggestion = known[key] || suggestions.new
        next unless suggestion.status == "pending"

        suggestion.update!(row)
      end
    end
  end

  # How complete the cards are.
  def coverage
    people = cards.people
    groups = cards.organisations
    { people: people.count,
      with_organisation: people.where(id: ContactLink.select(:person_contact_id)).count,
      with_email: people.where.not(email: [ nil, "" ]).count,
      with_phone: people.where.not(phone: [ nil, "" ]).count,
      with_city: people.where.not(city: "").count,
      organisations: groups.count,
      with_people: groups.where(id: ContactLink.select(:organisation_contact_id)).count }
  end

  private

  # Those of this reading: the hub's, or the owner's own.
  def suggestions = @hub.contact_suggestions.where(mailbox: @own_mailbox)

  # Only what the emails of that mailbox say, and that the hub has not found itself.
  def beyond_the_shared(found)
    said = @hub.contact_suggestions.shared.pluck(:key).to_set
    found.select { |key, row| row[:source] == "mail" && !said.include?(key) }
  end

  def cards = @hub.contacts.outside_demo

  def people = @people ||= cards.people.includes(:other_emails, :linked_organisations).to_a
  def groups = @groups ||= cards.organisations.includes(:other_emails).to_a
  def mail_contacts = @mail_contacts ||= MailContacts.new(@hub)

  def addresses(contact) = [ contact.email, *contact.other_emails.map(&:email) ].compact_blank.map(&:downcase)
  def domains(contact) = addresses(contact).filter_map { self.class.domain_of(_1) }.uniq - own_domains

  # The team's own: it is not an organisation to find, nor somebody to add.
  def own_domains = @own_domains ||= [ *@hub.mailboxes.confirmed.pluck(:email_address), *@own_mailbox&.email_address ].filter_map { self.class.domain_of(_1) }.uniq
  def ours?(name) = own_domains.any? { |d| ContactDuplicates.words_of(name).include?(d.split(".").first) }

  # Domain → the only organisation that has it: on its own card, else on the
  # card of a person linked to it alone. Two organisations for a domain: we don't guess.
  def organisation_by_domain
    @organisation_by_domain ||= begin
      own = Hash.new { |h, k| h[k] = Set.new }
      through = Hash.new { |h, k| h[k] = Set.new }
      groups.each { |g| domains(g).each { |d| own[d] << g } }
      people.each { |p| domains(p).each { |d| through[d] << p.linked_organisations.first } if p.linked_organisations.size == 1 }
      through.merge(own).filter_map { |domain, found| [ domain, found.first ] if found.one? }.to_h
    end
  end

  def organisations
    people.filter_map do |person|
      linked = person.linked_organisations
      domain, group = domains(person).lazy.map { |d| [ d, organisation_by_domain[d] ] }.find { _2 }
      if group
        next if linked.include?(group)

        row("organisation", person, group.id, source: "domain", evidence: domain, organisation: group)
      elsif linked.empty?
        unknown_organisation(person)
      end
    end
  end

  # No card has this domain: the signature may name the organisation.
  def unknown_organisation(person)
    signature = signature_of(person)
    if (name = signature&.dig(:organisation)).present?
      group = mail_contacts.organisation_named(name)
      return row("organisation", person, group&.id || ContactDuplicates.normalized_reason(name) || name.downcase, source: "mail", evidence: signature[:mailbox],
                 seen_on: signature[:on], organisation: group, details: { name: name })
    end

    domain = domains(person).find { |d| !named_after?(person, d) }
    row("organisation", person, domain, source: "domain", evidence: domain, details: { name: "" }) if domain
  end

  # lea@martin.exemple.org is a family, not an organisation.
  def named_after?(person, domain)
    root = domain.gsub(/[^a-z]/, "")
    ContactDuplicates.words_of(person.last_name).any? { |word| word.length > 2 && root.include?(word) }
  end

  def names
    people.filter_map do |person|
      next unless "#{person.first_name}#{person.last_name}".then { _1.blank? || _1.include?("@") }

      signature = signature_of(person)
      next if signature.nil? || signature[:last_name].blank?

      row("name", person, "#{signature[:first_name]} #{signature[:last_name]}".downcase, source: "mail", evidence: signature[:mailbox], seen_on: signature[:on],
          details: signature.slice(:first_name, :last_name))
    end
  end

  def phones
    (people + groups).filter_map do |contact|
      signature = signature_of(contact) if contact.phone.blank?
      next if signature.nil? || signature[:phone].blank?

      row("phone", contact, signature[:phone].gsub(/\D/, ""), source: "mail", evidence: signature[:mailbox], seen_on: signature[:on], details: signature.slice(:phone))
    end
  end

  # Where they said they leave from when they registered, else their signature.
  def places
    (people + groups).filter_map do |contact|
      next if contact.city.present? || contact.postal_code.present?

      if (registration = departures[contact.id])
        code, city = departure(registration)
        next if city.blank?

        row("place", contact, city.downcase, source: "registration", seen_on: registration.created_at.to_date,
            details: { postal_code: code, city: city, country: country(registration.departure_country) })
      elsif (signature = signature_of(contact)) && signature[:city].present?
        row("place", contact, signature[:city].downcase, source: "mail", evidence: signature[:mailbox], seen_on: signature[:on],
            details: { postal_code: "", city: signature[:city], country: "" })
      end
    end
  end

  # Some write the town where the postal code goes, or their street.
  def departure(registration)
    code, city = [ registration.departure_postal_code, registration.departure_city ].map { _1.to_s.squish }
    code, city = city, code if city.match?(/\A\d+\z/)
    [ code.match?(/\A[A-Z\d][A-Z\d -]{2,9}\z/i) && code.match?(/\d/) ? code : "", city.match?(/\A\d+\z/) ? "" : city ]
  end

  def departures
    @departures ||= Participant.where(contact_id: cards.select(:id)).where.not(departure_city: "").order(:created_at).index_by(&:contact_id)
  end

  def country(name) = name.to_s.strip.then { |n| n.match?(/\A[A-Za-z]{2}\z/) ? n.upcase : COUNTRIES.fetch(I18n.transliterate(n).downcase, "") }

  # Those to whom the team ANSWERED, and who have no card. A machine, a
  # newsletter or a mailbox of the team is nobody to add.
  def newcomers
    threads = MailConversation.visible.where(mailbox_id: read_mailboxes.select(:id), mail_newsletter_id: nil, bin: nil)
                              .where.not(last_inbound_at: nil).where.not(last_outbound_at: nil).where.not(correspondent_email: [ nil, "" ])
    emails = threads.group("LOWER(correspondent_email)").order(Arel.sql("MAX(last_message_at) DESC")).limit(@own_mailbox ? OWN_NEWCOMERS : NEWCOMERS).pluck(Arel.sql("LOWER(correspondent_email)"))
    emails -= (people + groups).flat_map { addresses(_1) }
    emails.reject! { |email| own_domains.include?(self.class.domain_of(email)) || !mail_contacts.outsider?(email) }
    signatures = read_signatures(emails)
    emails.filter_map do |email|
      next if (signature = signatures[email]).nil?

      origin = { source: "mail", evidence: signature[:mailbox], seen_on: signature[:on] }
      alike = mail_contacts.likely(signature.values_at(:first_name, :last_name).compact.join(" "))
      if alike.any?
        # The same name on one card: another address of theirs, not a second card.
        card = people.find { _1.id == alike.first[:id] } if alike.one?
        next card && row("email", card, email, **origin, details: { email: email })
      end

      signature[:organisation] ||= organisation_by_domain[self.class.domain_of(email)]&.organisation_name
      row("new_contact", nil, email, **origin, details: %i[first_name last_name organisation phone city].index_with { signature[_1].to_s }.merge(email: email))
    end
  end

  # The shared ones, or the only one its owner asked for.
  def read_mailboxes = @own_mailbox ? Mailbox.where(id: @own_mailbox.id) : @hub.mailboxes.confirmed

  # The best of the last emails somebody wrote to us.
  def signature_of(contact)
    @signatures ||= read_signatures((people + groups).flat_map { addresses(_1) })
    addresses(contact).lazy.filter_map { @signatures[_1] }.first
  end

  def read_signatures(emails)
    return {} if emails.empty?

    written = MailMessage.visible.where(mailbox_id: read_mailboxes.select(:id), outgoing: false, from_email: emails)
                         .where(mail_conversation_id: MailConversation.visible.where(bin: nil).select(:id))
    ranked = written.select("mail_messages.id, ROW_NUMBER() OVER (PARTITION BY from_email ORDER BY sent_at DESC, id DESC) AS rank")
    messages = MailMessage.where("mail_messages.id IN (SELECT id FROM (#{ranked.to_sql}) ranked WHERE rank <= #{MESSAGES})")
                          .select(:id, :mailbox_id, :from_email, :from_name, :body_text, :sent_at).order(sent_at: :desc)
    boxes = read_mailboxes.to_h { [ _1.id, _1.name ] }
    messages.group_by { _1.from_email.downcase }.transform_values do |list|
      list.map { |m| Mailboxes::Signature.new(name: m.from_name, text: Mailboxes::TextBody.new(m.body_text).text).to_h.compact_blank }
          .each { |found| found.delete(:organisation) if ours?(found[:organisation]) }
          .reduce { |best, older| older.merge(best) }
          .merge(mailbox: boxes[list.first.mailbox_id], on: list.first.sent_at.to_date)
    end
  end

  def row(kind, contact, value, source:, evidence: "", seen_on: nil, organisation: nil, details: {})
    { kind: kind, key: [ kind, contact&.id, value ].compact.join(":").first(250), contact: contact, organisation: organisation,
      source: source, evidence: evidence.to_s.first(250), seen_on: seen_on, details: details }
  end
end
