# The people who write to us, and their cards in the hub's contacts (Michael,
# 2026-12-23). The cards open to whoever has the Contacts lens, as everywhere.
class MailContacts
  AUTOMATIC = /\A(no-?reply|ne-?pas-?repondre|do-?not-?reply|mailer-daemon|postmaster|notifications?)\b|no-?reply|ne-?pas-?repondre/i
  SENDERS = 10
  LIKELY = 3

  def initialize(hub) = @hub = hub

  # The card that bears this address: a person first, an organisation otherwise.
  def known(email)
    return if email.blank?

    Contact.person_by_email(@hub, email) || @hub.contacts.organisations.portant_address(email).first
  end

  # Those who wrote here and have no card. The team needs none, nor do machines.
  def strangers(messages)
    messages.reject(&:outgoing).filter_map { |m| m.from_email&.downcase }.uniq.last(SENDERS)
            .select { |email| outsider?(email) }
  end

  # Neither a machine, nor the team, nor somebody who has their card.
  def outsider?(email) = !(email.match?(AUTOMATIC) || team?(email) || known(email))

  # What the email says of its author, to begin a card, and those it looks like.
  def draft(message)
    text = Mailboxes::TextBody.new(message.body_text).text
    { email: message.from_email, likely: likely(message.from_name) }.merge(Mailboxes::Signature.new(name: message.from_name, text: text).to_h)
  end

  # The same name, whatever its order, accents and case.
  def likely(name)
    words = ContactDuplicates.words_of(name)
    return [] if words.size < 2

    @hub.contacts.people.where("unaccent(lower(concat_ws(' ', first_name, last_name))) LIKE ?", "%#{Contact.sanitize_sql_like(words.max_by(&:length))}%")
        .limit(200).select { |c| ContactDuplicates.words_of("#{c.first_name} #{c.last_name}").sort == words.sort }.first(LIKELY)
        .map { |c| { id: c.id, name: c.civil_name, email: c.email } }
  end

  # A person, linked to their organisation; without any name, the organisation.
  def create!(first_name:, last_name:, email:, organisation:, phone:, city:)
    details = { email: email.to_s.strip.presence, phone: phone.to_s.squish.presence, city: city.to_s.squish }
    Contact.transaction do
      group = organisation_named(organisation)
      if first_name.blank? && last_name.blank? && organisation.present?
        next group.tap { |g| add_email!(g, details[:email]) } if group && details[:email]

        next group || @hub.contacts.create!(kind: "organisation", organisation_name: organisation.to_s.squish, **details)
      end

      contact = @hub.contacts.create!(kind: "person", first_name: first_name, last_name: last_name, **details)
      group ||= @hub.contacts.create!(kind: "organisation", organisation_name: organisation.to_s.squish) if organisation.present?
      contact.linked_organisations << group if group
      contact
    end
  end

  def add_email!(contact, email)
    contact.email.blank? ? contact.update!(email: email) : contact.other_emails.create!(email: email)
    contact.recording_for_spine&.record_event!(actor: Current.user, action: "updated", details: { "fields" => [ "email" ], "source" => "mail" })
    contact
  end

  def organisation_named(name)
    wanted = ContactDuplicates.normalized_reason(name) or return
    @hub.contacts.organisations.where("unaccent(lower(organisation_name)) LIKE ?", "%#{Contact.sanitize_sql_like(wanted.split.max_by(&:length))}%")
        .find { |c| ContactDuplicates.normalized_reason(c.organisation_name) == wanted }
  end

  private

  def team?(email)
    @hub.mailboxes.exists?(email_address: email) || User.find_by_any_email(email)&.then { |u| u.memberships.exists?(hub: @hub) }
  end
end
