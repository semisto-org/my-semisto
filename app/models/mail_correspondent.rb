# « Qui m'écrit »: one address, its card, its Academy registrations, its projects
# and what was already written with it. Each part follows its own lens: nil when
# the person who asks does not have it.
class MailCorrespondent
  EXCHANGES = 8

  def initialize(email, space:, hub:, projects:, contacts:, academy:, except: nil)
    @email = email.to_s.strip.downcase
    @space = space
    @hub = hub
    @projects = projects
    @contacts = contacts
    @academy = academy
    @except = except
  end

  def as_json(*)
    { email: @email, contact: (card if @contacts && contact), can_create: @contacts && contact.nil?,
      registrations: (registrations if @academy), projects: (held if @contacts), exchanges: exchanges }
  end

  private

  def contact
    return @contact if defined?(@contact)

    @contact = MailContacts.new(@hub).known(@email)
  end

  def card
    c = contact
    related = c.person? ? c.linked_organisations.order(:organisation_name) : c.linked_people.sorted_by_poster_name
    { id: c.id, name: c.civil_name, organisation: c.organisation?, emails: [ c.email.presence, *c.other_emails.order(:id).pluck(:email) ].compact, phone: c.phone.presence,
      place: c.city.presence || c.region.presence, related: related.map { |r| { id: r.id, name: r.civil_name } }, tags: c.tags.map(&:name).sort_by(&:downcase) }
  end

  def registrations
    return [] unless contact

    sessions = @projects.where(kind: "academy", is_template: false, status: %w[active archived])
    (Academio::PeopleHistory.new(sessions).participations([ contact.id ])[contact.id] || []).map do |pa|
      { id: pa.recording.id, name: pa.project.name, url: AcademyActivitiesResource.session_link(pa.project), from: pa.project.academy_first_day&.iso8601,
        to: pa.project.academy_last_day&.iso8601, status: I18n.t("academio.people.history.status.#{pa.status}", default: pa.status).upcase_first, due_cents: pa.due_cents }
    end
  end

  def held
    return [] unless contact

    @projects.where(id: ProjectHolder.where(contact: contact).select(:project_id)).order(:name).map { |p| { id: p.id, name: p.name } }
  end

  # The other conversations with them, whatever the mailbox and the address they used.
  def exchanges
    emails = [ @email, *(contact && @contacts ? [ contact.email, *contact.other_emails.pluck(:email) ] : []) ].compact_blank.map(&:downcase).uniq
    all = @space.conversations.at_work.where.not(id: @except)
    all = all.where(correspondent_email: emails).or(all.where(id: MailMessage.visible.where(from_email: emails).select(:mail_conversation_id)))
    { total: all.count, latest: @space.present(all.includes(:mailbox, :assignee, :newsletter).order(last_message_at: :desc, id: :desc).limit(EXCHANGES).to_a) }
  end
end
