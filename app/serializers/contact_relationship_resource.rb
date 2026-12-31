# The « Relation » tab of a contact's card (Michael, 2026-12-24, CRM lot 1):
# what was said with the person, in one feed, the next things to do with them,
# who follows them, and their place in their organisations.
#
# The feed mixes what the team noted by hand (`ContactInteraction`) with what
# the app already knows, each part under its own lens: the emails only for whoever
# has the Mail lens (`MailSpace`, personal mailbox left out when an account is
# borrowed), the Academy registrations only for whoever has the Academy lens.
# Nothing here shows more than those screens show to the same person.
class ContactRelationshipResource
  EMAILS = 20

  def initialize(contact, user:, hub:, mail_space: nil, academy_projects: nil)
    @contact = contact
    @user = user
    @hub = hub
    @mail_space = mail_space
    @academy_projects = academy_projects
  end

  def as_json(*)
    c = @contact
    {
      contact: { id: c.id, first_name: c.first_name.presence || c.display_name, person: c.person? },
      referent: c.referent && person(c.referent),
      people: ContactRelationshipPeople.of(@hub).map { |u| person(u) },
      me: @user.id,
      organisations: organisations,
      tasks: tasks,
      feed: (interactions + emails + registrations + requests + [ created ]).compact.sort_by { |i| [ i[:at] ? -Time.iso8601(i[:at]).to_f : 0, i[:id].to_s ] },
      kinds: ContactInteraction::KINDS,
      sources: { mail: !@mail_space.nil?, academy: !@academy_projects.nil? }
    }
  end

  def self.interaction(i, viewer:)
    { id: "interaction-#{i.id}", interaction_id: i.id, type: "interaction", kind: i.kind, at: i.occurred_at.iso8601,
      author: i.author && person(i.author), body_html: AcademyContactResource.html(i.body, "h1" => "h3", "h2" => "h3"),
      body_source_html: i.body&.body&.to_html.to_s, mine: i.author_id == viewer.id, automatic: false }
  end

  def self.person(user) = { id: user.id, name: user.full_name, short_name: user.display_name, handle: user.handle }

  def self.task(t)
    who = t.assignee
    { id: t.id, title: t.title, done: t.done?, due_on: t.due_on&.iso8601, url: t.path, place: t.place,
      assignee: who && person(who), created_at: t.created_at.iso8601 }
  end

  private

  def person(user) = self.class.person(user)

  def organisations
    return [] unless @contact.person?

    @contact.links_as_person.includes(organisation: { logo_attachment: :blob }).sort_by { |l| l.organisation.display_name.downcase }.map do |link|
      o = link.organisation
      { id: o.id, name: o.display_name, url: "/app/contacts/#{o.id}", logo_url: OrganisationLogo.url(o), role: link.role.presence, people: o.links_as_organisation.count - 1 }
    end
  end

  # The open ones first, by due date; a done one stays a week, to be undone if need be.
  def tasks
    ContactTask.visible_to(@user, @hub).where(contact: @contact).includes(:personal_reminder, recording: :recordable).to_a
               .reject { |t| t.done? && t.updated_at < 1.week.ago }
               .sort_by { |t| [ t.done? ? 1 : 0, t.due_on || Date.new(9999), t.created_at ] }
               .map { |t| self.class.task(t) }
  end

  def interactions
    @contact.interactions.chronological.includes(:author, :rich_text_body).map { |i| self.class.interaction(i, viewer: @user) }
  end

  # The conversations with them, whatever the mailbox and the address they used.
  def emails
    return [] unless @mail_space

    addresses = [ @contact.email, *@contact.other_emails.pluck(:email) ].compact_blank.map(&:downcase).uniq
    return [] if addresses.empty?

    all = @mail_space.conversations.at_work
    all = all.where(correspondent_email: addresses).or(all.where(id: MailMessage.visible.where(from_email: addresses).select(:mail_conversation_id)))
    @mail_space.present(all.includes(:mailbox, :assignee, :newsletter).order(last_message_at: :desc, id: :desc).limit(EMAILS).to_a).map do |row|
      { id: "email-#{row[:id]}", type: "email", kind: "email", at: row[:at], automatic: true, title: row[:subject].presence, snippet: row[:snippet].presence,
        mailbox: row.dig(:mailbox, :personal) ? nil : row.dig(:mailbox, :name), messages: row[:messages_count], url: "/app/mail/conversations/#{row[:id]}" }
    end
  end

  def registrations
    return [] unless @academy_projects

    sessions = @academy_projects.where(kind: "academy", is_template: false, status: %w[active archived])
    (Academio::PeopleHistory.new(sessions).participations([ @contact.id ])[@contact.id] || []).map do |pa|
      { id: "registration-#{pa.recording.id}", type: "registration", kind: "registration", at: pa.recording.created_at.iso8601, automatic: true,
        title: pa.project.name, url: AcademyActivitiesResource.session_link(pa.project), from: pa.project.academy_first_day&.iso8601,
        status: I18n.t("academio.people.history.status.#{pa.status}", default: pa.status).upcase_first }
    end
  end

  # CRM lot 2: the requests they made, at the day they came in.
  def requests
    @contact.contact_requests.includes(:pole, :owner).map do |r|
      { id: "request-#{r.id}", type: "request", kind: "request", at: r.created_at.iso8601, automatic: true, request_id: r.id, title: r.title,
        status: r.status, status_label: I18n.t("contact_requests.statuses.#{r.status}"), pole: ContactRequestResource.pole(r.pole),
        owner: r.owner && person(r.owner), url: "/app/contacts/requests?request=#{r.id}" }
    end
  end

  def created
    { id: "created", type: "created", kind: "created", at: @contact.created_at.iso8601, automatic: true }
  end
end
