# v2 : l'onglet « Annuaire » de l'Academy (`GET /api/v1/my/academy/directory/…`),
# sérialisé depuis ce que lit `Api::V1::MyAcademyDirectoryController` (les mêmes
# lectures que les écrans v1 `/academio/participants`, `/people/trainers`
# et `/academio/contacts`).
#
# DONNÉES PERSONNELLES : une ligne ne porte que ce que la v1 affiche à la même
# personne. L'identité : nom, initiales, personne ou organisation, et UNE ligne
# secondaire (l'e-mail, sinon le téléphone : `contact_secondary_line`). Les
# indicateurs : membre de l'ASBL ou non, jour de la dernière visite sur My
# Semisto. Rien d'autre du contact (ni adresse, ni notes, ni organisation liée).
# La recherche « hors annuaire » montre en plus l'e-mail ET le téléphone et
# toutes les étiquettes, comme la v1 (`_hors_annuaire`).
#
# La fiche d'un contact et sa création mènent aux écrans React
# (`/app/academy/contacts/…`).
class AcademyDirectoryResource
  # Ce que `Academio::ContactsDirectory` a posé pour une page de contacts.
  Context = Data.define(:contacts, :total, :page, :pages, :members_by_email, :asbl_members, :comments)

  class << self
    def participants(ctx, types:, type:, sessions:, session:, q:, activities:, summaries:)
      wrap_entry(ctx) do
        {
          filters: {
            q: q,
            type_id: type&.id,
            session_id: session&.id,
            types: types.map { |t| { id: t.id, name: t.name } },
            sessions: sessions.map { |s| { id: s.id, name: s.name, from: s.academy_first_day&.iso8601 } }
          },
          people: ctx.contacts.map do |contact|
            list = activities[contact.id] || []
            summary = summaries[contact.id]
            {
              contact: identity(contact),
              # La v1 montre les deux plus récentes et « +N » pour le reste.
              activities: list.first(2).map { |p| { id: p.id, name: p.name, url: AcademyActivitiesResource.session_link(p) } },
              more_activities: [ list.size - 2, 0 ].max,
              feedbacks: summary&.feedbacks.to_i,
              balance_due_cents: [ summary&.due_cents.to_i, 0 ].max,
              **indicators(ctx, contact)
            }
          end
        }
      end
    end

    def trainers(ctx, sessions:, types:)
      wrap_entry(ctx) do
        {
          actions: { add: "/app/academy/contacts/new?role=facilitator" },
          people: ctx.contacts.map do |contact|
            led = sessions[contact.id] || []
            upcoming, past = led.partition { |pr| upcoming?(pr) }
            gates = ((types[contact.id] || []) + led.filter_map(&:training_type)).uniq.sort_by(&:name)
            {
              contact: identity(contact),
              next_one: short_session(upcoming.first),
              upcoming: upcoming.size,
              past: past.size,
              types: gates.map { |t| { id: t.id, name: t.name, color: t.color.presence || ApplicationHelper::POLE_HEX["academy"] } }
            }
          end
        }
      end
    end

    def network(ctx, q:, labels:, label:, elsewhere:)
      wrap_entry(ctx) do
        {
          actions: { add: "/app/academy/contacts/new" },
          filters: { q: q, tag_id: label&.id, labels: labels.map { |t| { id: t.id, name: t.name } } },
          contacts: ctx.contacts.map do |contact|
            {
              contact: identity(contact),
              labels: contact.tags.reject { |t| t.name.casecmp?(Contact::ACADEMY_TAG) }.map(&:name).sort,
              **indicators(ctx, contact),
              comments: ctx.comments[contact.id].to_i
            }
          end,
          outside_directory: elsewhere && {
            total: elsewhere[:total],
            contacts: elsewhere[:contacts].map do |contact|
              {
                id: contact.id,
                name: contact.display_name,
                initials: initials(contact),
                organisation: contact.organisation?,
                email: contact.email.presence,
                phone: contact.phone.presence,
                labels: contact.tags.map(&:name).sort
              }
            end,
            create_url: "/app/academy/contacts/new?#{{ q: q }.to_query}"
          }
        }
      end
    end

    # Les sous-onglets de « Annuaire », comme `academio/_nav`.
    def subtabs = AcademyActivitiesResource.subtabs(:contacts)

    private

    def wrap_entry(ctx)
      {
        academy_directory: {
          tabs: AcademyActivitiesResource.tabs,
          subtabs: subtabs,
          total: ctx.total,
          page: ctx.page,
          pages: ctx.pages,
          **yield
        }
      }
    end

    # La cellule « Contact » de la v1 (`academio/contacts/_identity`).
    def identity(contact)
      {
        id: contact.id,
        name: contact.display_name,
        initials: initials(contact),
        organisation: contact.organisation?,
        row: contact.email.presence || contact.phone.presence,
        url: "/app/academy/contacts/#{contact.id}"
      }
    end

    # `ContactsHelper#contact_initials`.
    def initials(contact)
      parts = contact.display_name.to_s.split(/[\s.@]+/).reject(&:blank?)
      (parts.first(2).map { |p| p[0] }.join.presence || "?").upcase
    end

    # `academio/contacts/_indicators` : le membre EFFECTIF (relié, sinon celui
    # qui porte l'e-mail du contact), membre de l'ASBL ou non, et le jour de sa
    # dernière visite.
    def indicators(ctx, contact)
      member = contact.member || (contact.email.present? && ctx.members_by_email[contact.email.downcase]) || nil
      {
        asbl_member: member ? ctx.asbl_members.include?(member.id) : false,
        last_visit: member&.last_seen_at&.to_date&.iso8601
      }
    end

    # `Project#academy_sessions_past?` (same cut as AcademioHelper#academio_upcoming_session?).
    def upcoming?(project) = !project.academy_sessions_past?

    def short_session(project)
      project && {
        id: project.id,
        name: project.name,
        url: AcademyActivitiesResource.session_link(project),
        from: project.academy_first_day&.iso8601,
        until: project.academy_last_day&.iso8601
      }
    end
  end
end
