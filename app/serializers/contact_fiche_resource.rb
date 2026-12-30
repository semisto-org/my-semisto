# v2 (C2) : la fiche d'un contact dans la lentille Contacts
# (`GET /api/v1/my/contacts/:id`) et son formulaire (`GET /api/v1/my/contacts/nouveau`,
# `GET /api/v1/my/contacts/:id/modifier`), sérialisés depuis ce que lit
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
class ContactFicheResource
  CHEMINS = Rails.application.routes.url_helpers

  class << self
    # academy : nil (pas de lentille Academy), sinon { participations:, facilitations: }.
    # admin : le lecteur est admin du hub (l'onglet Accès, C4, n'est que pour lui).
    def fiche(contact, academy:, admin: false)
      personne = contact.person?
      liees = personne ? contact.linked_organisations.with_attached_logo.order(:organisation_name).to_a : contact.linked_people.order(:last_name, :first_name).to_a
      recording = contact.recording
      a = AcademyContactResource

      {
        contacts_fiche: {
          contact: {
            id: contact.id,
            nom: contact.display_name,
            initiales: a.initiales(contact),
            organisation: contact.organisation?,
            email: contact.email.presence,
            autres_emails: contact.other_emails.order(:id).map { |e| { id: e.id, email: e.email } },
            telephone: contact.phone.presence,
            tva: contact.vat_number.presence,
            linkedin: personne ? UrlWeb.sure(contact.linkedin_url) : nil,
            site: personne ? nil : UrlWeb.sure(contact.website_url),
            # The logo, and whether there is a place to look for one.
            logo_url: OrganisationLogo.url(contact),
            logo_cherchable: OrganisationLogo.site_for(contact).present?,
            region: personne ? contact.region.presence : nil,
            derniere_visite: personne ? a.derniere_visite(contact) : nil,
            stage: a.stage(contact),
            adhesion_declinee: a.adhesion_declinee(contact),
            etiquettes: contact.tags.map(&:name).sort_by(&:downcase),
            liees: {
              titre: I18n.t(personne ? "ui.organisations_liees" : "ui.personnes_liees"),
              contacts: liees.map { |c| { id: c.id, nom: c.display_name, url: "/app/contacts/#{c.id}", logo_url: OrganisationLogo.url(c) } }
            },
            notes_html: a.html(contact.notes, "h1" => "h3", "h2" => "h3")
          },
          liens: {
            modifier: "/app/contacts/#{contact.id}/modifier",
            fusion: "/app/contacts/fusion?contact_id=#{contact.id}"
          },
          # L'onglet Accès (C4) : admins du hub, personnes seulement, comme en v1.
          onglet_acces: personne && admin,
          academy: academy && historique(academy),
          bookmarked: recording ? recording.bookmarked?(Current.user) : false,
          commentable: recording.present?,
          commentaires: recording ? recording.comments.includes(:creator, :recordable).map { |c| a.commentaire(c) } : [],
          activite: recording ? recording.events.recent.includes(:actor).limit(20).map { |e| a.evenement(e) } : []
        }
      }
    end

    # `contacts/_form` : les champs de la v1 (`ContactAttributesWritable`), pré-remplis
    # à la modification ; les organisations liées d'une personne à la modification
    # seulement, comme en v1.
    def formulaire(contact, organisations:, etiquettes_du_hub:)
      edition = contact.persisted?
      personne = contact.person?
      valeurs = {
        kind: contact.kind,
        organisation_name: contact.organisation_name.to_s,
        first_name: contact.first_name.to_s,
        last_name: contact.last_name.to_s,
        email: contact.email.to_s,
        phone: contact.phone.to_s,
        tag_list: contact.tags.map(&:name).join(", ")
      }
      if edition
        valeurs.merge!(vat_number: contact.vat_number.to_s, street: contact.street.to_s, postal_code: contact.postal_code.to_s,
                       city: contact.city.to_s, country: contact.country.to_s, linkedin_url: contact.linkedin_url.to_s,
                       website_url: contact.website_url.to_s,
                       region: contact.region.to_s, internship_invited: contact.internship_invited?, send_internship_invitation: false)
      end
      formulaire = {
        onglets: [],
        titre: I18n.t(edition ? "ui.modifier_le_contact" : "ui.nouveau_contact"),
        role: nil,
        aide: "",
        retour: edition ? { libelle: contact.display_name, url: "/app/contacts/#{contact.id}" } : { libelle: "Contacts", url: "/app/contacts" },
        valeurs: valeurs,
        etiquettes_du_hub: etiquettes_du_hub,
        notes_html: edition ? contact.notes&.body&.to_html.to_s : "",
        # L'éditeur garde les fichiers joints (voir `AcademyContactResource`).
        notes_editable: !edition || EditeurRiche.relisible_avec_pieces?(contact.notes),
        notes_source_html: (edition && EditeurRiche.relisible_avec_pieces?(contact.notes) ? CorpsRicheAvecPieces.source_html(contact.notes) : "")
      }
      if edition
        formulaire.merge!(contact_id: contact.id,
                          organisations: personne ? organisations.map { |o| { id: o.id, nom: o.display_name } } : [],
                          organisations_liees: personne ? contact.linked_organisations.pluck(:id) : [],
                          edition_v1: CHEMINS.edit_contacto_contact_path(contact))
      end
      { contacts_formulaire: formulaire }
    end

    private

    def historique(academy)
      a = AcademyContactResource
      suivies = academy[:participations].map { |pa| a.participation(pa) }
      animees = academy[:facilitations].map do |projet|
        { id: projet.id, nom: projet.name, url: AcademyActivitiesResource.lien_session(projet),
          du: projet.academy_first_day&.iso8601, au: projet.academy_last_day&.iso8601 }
      end
      return nil if suivies.empty? && animees.empty?

      { suivies: suivies, animees: animees }
    end
  end
end
