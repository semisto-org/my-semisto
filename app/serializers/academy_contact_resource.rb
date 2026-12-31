# v2 : la fiche d'un contact vue depuis l'Academy (`GET /api/v1/my/academy/contacts/:id`)
# et le formulaire de création (`GET /api/v1/my/academy/contacts/new`), sérialisés
# depuis ce que lit `Api::V1::MyAcademyContactsController`.
#
# DONNÉES PERSONNELLES : la fiche porte ce que l'écran v1 `/academio/contacts/:id`
# montre à la même personne (`contacts/_detail` dans la lentille Academy, puis
# `academio/contacts/_history`), rien de plus : identité, coordonnées, n° de TVA,
# LinkedIn et région (personne), dernière connexion à My Semisto, statut de stage,
# adhésion déclinée, étiquettes, organisations ou personnes liées, notes, sessions
# suivies (statut, payé, reste dû, retours, échéancier) et animées, commentaires
# et journal d'activité. Ni l'adresse de facturation (la v1 ne l'affiche pas sur
# la fiche), ni les gestes réservés à Contacto.
class AcademyContactResource
  class << self
    include ActionView::Helpers::DateHelper

    # in_scope : ids => Set des ids que la fiche Academy peut ouvrir
    # (une organisation liée hors de l'annuaire n'a pas de fiche ici).
    def record_sheet(contact, participations:, facilitations:, in_scope:)
      person = contact.person?
      linked = person ? contact.linked_organisations.order(:organisation_name).to_a : contact.linked_people.order(:last_name, :first_name).to_a
      working = in_scope.call(linked.map(&:id))
      recording = contact.recording

      {
        academy_contact: {
          tabs: AcademyActivitiesResource.tabs,
          contact: {
            id: contact.id,
            name: contact.display_name,
            initials: initials(contact),
            organisation: contact.organisation?,
            email: contact.email.presence,
            phone: contact.phone.presence,
            vat: contact.vat_number.presence,
            linkedin: person ? UrlWeb.sure(contact.linkedin_url) : nil, # durcissement : http(s) seulement, l'écran en fait un lien
            region: person ? contact.region.presence : nil,
            last_visit: person ? last_visit(contact) : nil,
            stage: stage(contact),
            membership_declined: membership_declined(contact),
            labels: contact.tags.map(&:name).sort_by(&:downcase),
            linked: {
              title: I18n.t(person ? "ui.organisations_liees" : "ui.personnes_liees"),
              contacts: linked.map { |c| { id: c.id, name: c.display_name, url: working.include?(c.id) ? "/app/academy/contacts/#{c.id}" : nil } }
            },
            notes_html: html(contact.notes, "h1" => "h3", "h2" => "h3"),
            edit_url: "/app/academy/contacts/#{contact.id}/edit"
          },
          history: {
            followed: participations.map { |pa| participation(pa) },
            led: facilitations.map do |project|
              { id: project.id, name: project.name, url: AcademyActivitiesResource.session_link(project),
                from: project.academy_first_day&.iso8601, until: project.academy_last_day&.iso8601 }
            end
          },
          bookmarked: recording ? recording.bookmarked?(Current.user) : false,
          commentable: recording.present?,
          comments: recording ? recording.comments.includes(:creator, :recordable).map { |c| comment(c) } : [],
          activity: recording ? recording.events.recent.includes(:actor).limit(20).map { |e| event(e) } : []
        }
      }
    end

    def form(contact, trainer:, labels:, hub_labels:)
      {
        academy_contact_form: {
          tabs: AcademyActivitiesResource.tabs,
          title: I18n.t(trainer ? "academio.people.new_facilitator" : "academio.contacts.new"),
          role: trainer ? "facilitator" : nil,
          help: I18n.t(trainer ? "academio.people.new_facilitator_hint" : "academio.contacts.new_hint"),
          return_to: trainer ? { label: I18n.t("academio.subtabs.facilitators"), url: "/app/academy/directory/trainers" }
                            : { label: I18n.t("academio.subtabs.directory"), url: "/app/academy/directory/network" },
          field_values: {
            kind: contact.kind,
            organisation_name: contact.organisation_name.to_s,
            first_name: contact.first_name.to_s,
            last_name: contact.last_name.to_s,
            email: contact.email.to_s,
            phone: contact.phone.to_s,
            tag_list: labels.join(", ")
          },
          hub_labels: hub_labels
        }
      }
    end

    # `Academio::ContactsController#edit` (`contacts/_form`) : tous les champs
    # pré-remplis, les étiquettes du contact, ses organisations liées et celles
    # qu'on peut lier (une personne seulement), les notes en HTML.
    def edition_form(contact, organisations:, hub_labels:)
      person = contact.person?
      {
        academy_contact_form: {
          tabs: AcademyActivitiesResource.tabs,
          title: I18n.t("ui.modifier_le_contact"),
          role: nil,
          help: "",
          return_to: { label: contact.display_name, url: "/app/academy/contacts/#{contact.id}" },
          contact_id: contact.id,
          field_values: {
            kind: contact.kind,
            organisation_name: contact.organisation_name.to_s,
            first_name: contact.first_name.to_s,
            last_name: contact.last_name.to_s,
            email: contact.email.to_s,
            phone: contact.phone.to_s,
            tag_list: contact.tags.map(&:name).join(", "),
            vat_number: contact.vat_number.to_s,
            street: contact.street.to_s,
            postal_code: contact.postal_code.to_s,
            city: contact.city.to_s,
            country: contact.country.to_s,
            linkedin_url: contact.linkedin_url.to_s,
            website_url: contact.website_url.to_s,
            region: contact.region.to_s,
            internship_invited: contact.internship_invited?,
            send_internship_invitation: false
          },
          notes_html: contact.notes&.body&.to_html.to_s,
          # L'éditeur garde les fichiers joints : le corps avec ses pièces
          # (`<action-text-attachment sgid>`) ; autre chose qu'un fichier, et
          # les notes se modifient en v1.
          notes_editable: RichEditor.readable_back_with_attachments?(contact.notes),
          notes_source_html: (RichBodyWithAttachments.source_html(contact.notes) if RichEditor.readable_back_with_attachments?(contact.notes)),
          organisations: person ? organisations.map { |o| { id: o.id, name: o.display_name } } : [],
          linked_organisations: person ? contact.linked_organisations.pluck(:id) : [],
          hub_labels: hub_labels
        }
      }
    end

    def comment(rec)
      {
        id: rec.id,
        author: rec.creator && { id: rec.creator.id, name: rec.creator.display_name },
        created_on: rec.created_at.iso8601,
        body_html: html(rec.recordable.body, "h1" => "h3", "h2" => "h3")
      }
    end

    # Les pièces que la fiche Contacts (`ContactRecordResource`) partage avec
    # celle-ci : la même lecture, écrite une fois.

    def participation(pa)
      plan = pa.payment_plan
      {
        session: { id: pa.project.id, name: pa.project.name, url: AcademyActivitiesResource.session_link(pa.project) },
        from: pa.project.academy_first_day&.iso8601,
        until: pa.project.academy_last_day&.iso8601,
        status: pa.status,
        status_label: I18n.t("academio.people.history.status.#{pa.status}", default: pa.status),
        feedbacks: pa.feedbacks,
        paid_cents: pa.paid_cents,
        remainder_cents: pa.due_cents,
        schedule: plan && plan.payment_installments.map { |inst| due_date(inst) },
        # « Gérer dans la formation » (un échéancier existe) ou « Proposer un
        # échéancier » (il reste dû) : la ligne de l'inscription, « Encaisser »
        # déplié, dans l'écran v2 de la session (`academio_collect_path`).
        collect_url: (plan || pa.due_cents.positive?) ? collect_url(pa) : nil
      }
    end

    def due_date(inst)
      state = inst.state(Date.current)
      {
        id: inst.id,
        amount_cents: inst.amount_cents,
        due_date: inst.due_on&.iso8601,
        label: inst.label.presence,
        state: state.to_s,
        state_label: state == :partial ? I18n.t("echeancier.state.partial", amount: euros(inst.remaining_cents)) : I18n.t("echeancier.state.#{state}")
      }
    end

    # `AcademioHelper#academio_collect_path`.
    def collect_url(pa)
      root = pa.project.training_root
      return Academio::ReactLinks.project(pa.project.id) unless root

      Academio::ReactLinks.session(root.id) + "?collect=#{pa.recording.id}"
    end

    def event(e)
      { id: e.id, actor: e.actor&.display_name, action: I18n.t("ui.action_#{e.action}", default: e.action), le: e.created_at.iso8601 }
    end

    # `contacts/_last_seen` : la plus récente des deux traces, « Jamais » pour
    # qui a un accès sans être jamais venu ; rien du tout sans accès.
    def last_visit(contact)
      member = full_member(contact)
      return nil unless member

      seen = [ member.last_seen_at, member.user&.last_seen_at ].compact.max
      if seen
        { le: seen.iso8601, label: I18n.t("ui.contacts_last_seen_ago", time: time_ago_in_words(seen)) }
      elsif member.user.present? || member.portal_reachable?
        { le: nil, label: I18n.t("ui.contacts_last_seen_never") }
      end
    end

    def stage(contact)
      return nil unless contact.internship_invited?

      member = contact.member
      if member&.internship_available?
        I18n.t("internships.contact.status_available", date: I18n.l(member.internship_available_since.to_date, format: "%-d %b %Y"))
      else
        I18n.t("internships.contact.status_invited")
      end
    end

    # Epic #355 (P4) : le choix le plus récent d'une inscription par formulaire,
    # effacé si la personne est devenue membre entre-temps.
    def membership_declined(contact)
      choice = contact.participants.where(source: "form").order(:created_at).last
      return nil if choice.nil? || choice.membership_opt_in?
      return nil if contact.member&.member_enrollments&.exists?(hub: contact.hub)

      I18n.t("ui.adhesion_declinee_le", date: I18n.l(choice.created_at.to_date, format: "%-d %b %Y"))
    end

    def full_member(contact)
      contact.member || (contact.email.present? ? Member.find_by_any_email(contact.email.downcase) : nil)
    end

    def initials(contact)
      parts = contact.display_name.to_s.split(/[\s.@]+/).reject(&:blank?)
      (parts.first(2).map { |p| p[0] }.join.presence || "?").upcase
    end

    def euros(cents) = ActiveSupport::NumberHelper.number_to_currency(cents / 100.0, unit: "€", format: "%n %u", separator: ",", delimiter: " ")

    # Le rendu d'ActionText, assaini ; les titres descendent sous ceux de la page.
    def html(rich_text, titles = {})
      return nil if rich_text.blank? || rich_text.body.blank?

      fragment = Nokogiri::HTML5.fragment(rich_text.to_s)
      titles.each { |de, to| fragment.css(de).each { _1.name = to } }
      fragment.to_html
    end

    private :due_date, :collect_url, :full_member, :euros
  end
end
