# « Cités dans cette réunion » (CRM lot 4, Michael 2026-12-24): the people and
# organisations of the hub's Contacts named in what the meeting left in writing
# (the minutes, the description of each point and its shared note), to attach
# to their card in one click.
#
# A plain reading, no Nova: a contact is cited when their full name appears,
# accents and case aside, on word boundaries. A person needs both names (a
# first name alone would cite half the hub); an organisation needs four
# letters. The hub's own members are left out: the team is cited in every
# meeting, and their card is not a relationship to follow.
class MeetingContacts
  Cited = Data.define(:contact, :excerpt, :attached)

  EXCERPT = 240
  ORGANISATION_MIN = 4

  def initialize(entry, hub:)
    @entry = entry
    @hub = hub
  end

  def cited
    return [] if text.blank?

    haystack = fold(text)
    attached = ContactInteraction.where(schedule_entry_id: @entry.id).pluck(:contact_id).to_set
    candidates.filter_map do |contact|
      at = names(contact).filter_map { |name| haystack =~ /(?<![[:alnum:]])#{Regexp.escape(name)}(?![[:alnum:]])/ }.min
      Cited.new(contact: contact, excerpt: excerpt(at), attached: attached.include?(contact.id)) if at
    end.sort_by { |c| [ c.attached ? 1 : 0, c.contact.display_name.downcase ] }
  end

  # The trace on the card: a meeting, on the meeting's day, with the sentence
  # where the contact was named and the way back to the meeting.
  def attach!(contact, by:)
    found = cited.find { |c| c.contact.id == contact.id }
    return nil unless found

    contact.interactions.find_or_create_by!(schedule_entry_id: @entry.id) do |i|
      i.kind = "meeting"
      i.author = by
      i.occurred_at = @entry.starts_at || Time.current
      i.body = body(found.excerpt)
    end
  end

  def text
    @text ||= [
      @entry.minutes.to_plain_text,
      *@entry.agenda_items.includes(:rich_text_description, note: :rich_text_body).flat_map { |item| [ item.description_text, item.note&.body&.to_plain_text ] }
    ].compact_blank.map { |t| t.gsub(/[[:blank:]]+/, " ") }.join("\n")
  end

  private

  def candidates
    team = @hub.users.pluck(:email_address)
    @hub.contacts.outside_demo
        .where("(kind = 'person' AND COALESCE(BTRIM(first_name), '') <> '' AND COALESCE(BTRIM(last_name), '') <> '') OR (kind = 'organisation' AND LENGTH(BTRIM(COALESCE(organisation_name, ''))) >= ?)", ORGANISATION_MIN)
        .where("contacts.email IS NULL OR LOWER(BTRIM(contacts.email)) NOT IN (?)", team.presence || [ "" ])
        .to_a
  end

  def names(contact)
    if contact.organisation?
      [ fold(contact.organisation_name).squish ]
    else
      first, last = fold(contact.first_name).squish, fold(contact.last_name).squish
      [ "#{first} #{last}", "#{last} #{first}" ]
    end.reject { |n| n.length < ORGANISATION_MIN }
  end

  # Character by character, so a position in the folded text is a position in
  # the text itself (the excerpt is cut from the latter).
  def fold(s)
    s.to_s.each_char.map do |c|
      f = c.unicode_normalize(:nfd).gsub(/\p{Mn}/, "").downcase
      f.length == 1 ? f : c
    end.join.tr("’", "'")
  end

  def excerpt(at)
    plain = text
    start = plain.rindex(/[.!?\n]\s/, at)&.+(2) || 0
    stop = plain.index(/[.!?](\s|\z)|\n/, at)&.+(1) || plain.length
    plain[start...stop].squish.truncate(EXCERPT)
  end

  def body(excerpt)
    link = ApplicationController.helpers.link_to(@entry.recording&.title.presence || "la réunion", "/app/meetings/#{@entry.recording&.id}")
    quote = ERB::Util.html_escape(excerpt)
    "<p>Cité dans #{link} : « #{quote} »</p>"
  end
end
