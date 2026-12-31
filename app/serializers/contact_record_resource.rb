# v2 (C2) : la fiche d'un contact dans la lentille Contacts
# (`GET /api/v1/my/contacts/:id`) et son formulaire (`GET /api/v1/my/contacts/new`,
# `GET /api/v1/my/contacts/:id/edit`), sérialisés depuis ce que lit
# `Api::V1::MyContactsController`.
#
# DONNÉES PERSONNELLES : la fiche porte ce que l'écran v1 `/contacto/contacts/:id`
# (`contacts/_detail`) montre à la même personne, rien de plus : identité,
# coordonnées, n° de TVA, LinkedIn et région (personne), dernière connexion à
# My Semisto, statut de stage, adhésion déclinée, étiquettes, organisations ou
# personnes liées, notes, commentaires et journal d'activité. L'historique
# Academy (sessions suivies, payé, reste dû) n'y est QUE pour qui a aussi la
# lentille Academy : c'est ce que la fiche Academy lui montre déjà.
# L'adresse de facturation ne se lit que dans le formulaire, comme en v1.
class ContactRecordResource
  PATHS = Rails.application.routes.url_helpers

  class << self
    # academy : nil (pas de lentille Academy), sinon { participations:, facilitations: }.
    # admin : le lecteur est admin du hub (l'onglet Accès, C4, n'est que pour lui).
    def record_sheet(contact, academy:, admin: false)
      person = contact.person?
      linked = person ? contact.linked_organisations.with_attached_logo.order(:organisation_name).to_a : contact.linked_people.order(:last_name, :first_name).to_a
      recording = contact.recording
      a = AcademyContactResource

      {
        contacts_record: {
          contact: {
            id: contact.id,
            name: contact.display_name,
            initials: a.initials(contact),
            organisation: contact.organisation?,
            email: contact.email.presence,
            other_emails: contact.other_emails.order(:id).map { |e| { id: e.id, email: e.email } },
            phone: contact.phone.presence,
            vat: contact.vat_number.presence,
            linkedin: person ? UrlWeb.sure(contact.linkedin_url) : nil,
            site: person ? nil : UrlWeb.sure(contact.website_url),
            # The logo, and whether there is a place to look for one.
            logo_url: OrganisationLogo.url(contact),
            searchable_logo: OrganisationLogo.site_for(contact).present?,
            region: person ? contact.region.presence : nil,
            last_visit: person ? a.last_visit(contact) : nil,
            stage: a.stage(contact),
            membership_declined: a.membership_declined(contact),
            labels: contact.tags.map(&:name).sort_by(&:downcase),
            linked: {
              title: I18n.t(person ? "ui.organisations_liees" : "ui.personnes_liees"),
              contacts: linked.map { |c| { id: c.id, name: c.display_name, url: "/app/contacts/#{c.id}", logo_url: OrganisationLogo.url(c) } }
            },
            notes_html: a.html(contact.notes, "h1" => "h3", "h2" => "h3")
          },
          links: {
            edit: "/app/contacts/#{contact.id}/edit",
            merging: "/app/contacts/merge?contact_id=#{contact.id}"
          },
          # L'onglet Accès (C4) : admins du hub, personnes seulement, comme en v1.
          access_tab: person && admin,
          academy: academy && history(academy),
          bookmarked: recording ? recording.bookmarked?(Current.user) : false,
          commentable: recording.present?,
          comments: recording ? recording.comments.includes(:creator, :recordable).map { |c| a.comment(c) } : [],
          activity: recording ? recording.events.recent.includes(:actor).limit(20).map { |e| a.event(e) } : []
        }
      }
    end

    # `contacts/_form` : les champs de la v1 (`ContactAttributesWritable`), pré-remplis
    # à la modification ; les organisations liées d'une personne à la modification
    # seulement, comme en v1.
    def form(contact, organisations:, hub_labels:)
      edition = contact.persisted?
      person = contact.person?
      values = {
        kind: contact.kind,
        organisation_name: contact.organisation_name.to_s,
        first_name: contact.first_name.to_s,
        last_name: contact.last_name.to_s,
        email: contact.email.to_s,
        phone: contact.phone.to_s,
        tag_list: contact.tags.map(&:name).join(", ")
      }
      if edition
        values.merge!(vat_number: contact.vat_number.to_s, street: contact.street.to_s, postal_code: contact.postal_code.to_s,
                       city: contact.city.to_s, country: contact.country.to_s, linkedin_url: contact.linkedin_url.to_s,
                       website_url: contact.website_url.to_s,
                       region: contact.region.to_s, internship_invited: contact.internship_invited?, send_internship_invitation: false)
      end
      form = {
        tabs: [],
        title: I18n.t(edition ? "ui.modifier_le_contact" : "ui.nouveau_contact"),
        role: nil,
        help: "",
        return_to: edition ? { label: contact.display_name, url: "/app/contacts/#{contact.id}" } : { label: "Contacts", url: "/app/contacts" },
        field_values: values,
        hub_labels: hub_labels,
        notes_html: edition ? contact.notes&.body&.to_html.to_s : "",
        # L'éditeur garde les fichiers joints (voir `AcademyContactResource`).
        notes_editable: !edition || RichEditor.readable_back_with_attachments?(contact.notes),
        notes_source_html: (edition && RichEditor.readable_back_with_attachments?(contact.notes) ? RichBodyWithAttachments.source_html(contact.notes) : "")
      }
      if edition
        form.merge!(contact_id: contact.id,
                          organisations: person ? organisations.map { |o| { id: o.id, name: o.display_name } } : [],
                          linked_organisations: person ? contact.linked_organisations.pluck(:id) : [],
                          edition_v1: PATHS.edit_contacto_contact_path(contact))
      end
      { contacts_form: form }
    end

    private

    def history(academy)
      a = AcademyContactResource
      followed = academy[:participations].map { |pa| a.participation(pa) }
      led = academy[:facilitations].map do |project|
        { id: project.id, name: project.name, url: AcademyActivitiesResource.session_link(project),
          from: project.academy_first_day&.iso8601, until: project.academy_last_day&.iso8601 }
      end
      return nil if followed.empty? && led.empty?

      { followed: followed, led: led }
    end
  end
end
