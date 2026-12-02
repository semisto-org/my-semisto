# v2 : l'onglet « Annuaire » de l'Academy (`GET /api/v1/my/academy/annuaire/…`),
# sérialisé depuis ce que lit `Api::V1::MyAcademyAnnuaireController` (les mêmes
# lectures que les écrans v1 `/academio/participants`, `/people/trainers`,
# `/people/venues` et `/academio/contacts`).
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
# (`/app/academy/contacts/…`) ; la fiche d'un lieu et son ajout restent en v1
# tant que leur version React n'existe pas.
class AcademyAnnuaireResource
  CHEMINS = Rails.application.routes.url_helpers

  # Ce que `Academio::ContactsDirectory` a posé pour une page de contacts.
  Contexte = Data.define(:contacts, :total, :page, :pages, :membres_par_email, :membres_asbl, :commentaires)

  class << self
    def participants(ctx, types:, type:, sessions:, session:, q:, activites:, resumes:)
      envelopper(ctx) do
        {
          filtres: {
            q: q,
            type_id: type&.id,
            session_id: session&.id,
            types: types.map { |t| { id: t.id, nom: t.name } },
            sessions: sessions.map { |s| { id: s.id, nom: s.name, du: s.academy_first_day&.iso8601 } }
          },
          personnes: ctx.contacts.map do |contact|
            liste = activites[contact.id] || []
            resume = resumes[contact.id]
            {
              contact: identite(contact),
              # La v1 montre les deux plus récentes et « +N » pour le reste.
              activites: liste.first(2).map { |p| { id: p.id, nom: p.name, url: AcademyActivitiesResource.lien_session(p) } },
              activites_en_plus: [ liste.size - 2, 0 ].max,
              retours: resume&.feedbacks.to_i,
              solde_du_cents: [ resume&.due_cents.to_i, 0 ].max,
              **indicateurs(ctx, contact)
            }
          end
        }
      end
    end

    def formateurs(ctx, sessions:, types:)
      envelopper(ctx) do
        {
          actions: { ajouter: "/app/academy/contacts/new?role=facilitator" },
          personnes: ctx.contacts.map do |contact|
            animees = sessions[contact.id] || []
            a_venir, passees = animees.partition { |pr| a_venir?(pr) }
            portes = ((types[contact.id] || []) + animees.filter_map(&:training_type)).uniq.sort_by(&:name)
            {
              contact: identite(contact),
              prochaine: session_courte(a_venir.first),
              a_venir: a_venir.size,
              passees: passees.size,
              types: portes.map { |t| { id: t.id, nom: t.name, couleur: t.color.presence || ApplicationHelper::POLE_HEX["academy"] } }
            }
          end
        }
      end
    end

    def lieux(lieux:, sessions:)
      {
        academy_annuaire: {
          onglets: AcademyActivitiesResource.onglets,
          sous_onglets: sous_onglets,
          actions: { ajouter: CHEMINS.academio_locations_path(new: 1) },
          lieux: lieux.map do |lieu|
            liste = (sessions[lieu.id] || []).sort_by { |pr| [ pr.academy_first_day || Date.new(9999), pr.name ] }
            a_venir, passees = liste.partition { |pr| a_venir?(pr) }
            {
              id: lieu.id,
              nom: lieu.name,
              prochaine: session_courte(a_venir.first),
              a_venir: a_venir.size,
              passees: passees.size,
              fiche_url: CHEMINS.edit_academio_location_path(lieu)
            }
          end
        }
      }
    end

    def reseau(ctx, q:, etiquettes:, etiquette:, ailleurs:)
      envelopper(ctx) do
        {
          actions: { ajouter: "/app/academy/contacts/new" },
          filtres: { q: q, tag_id: etiquette&.id, etiquettes: etiquettes.map { |t| { id: t.id, nom: t.name } } },
          contacts: ctx.contacts.map do |contact|
            {
              contact: identite(contact),
              etiquettes: contact.tags.reject { |t| t.name.casecmp?(Contact::ACADEMY_TAG) }.map(&:name).sort,
              **indicateurs(ctx, contact),
              commentaires: ctx.commentaires[contact.id].to_i
            }
          end,
          hors_annuaire: ailleurs && {
            total: ailleurs[:total],
            contacts: ailleurs[:contacts].map do |contact|
              {
                id: contact.id,
                nom: contact.display_name,
                initiales: initiales(contact),
                organisation: contact.organisation?,
                email: contact.email.presence,
                telephone: contact.phone.presence,
                etiquettes: contact.tags.map(&:name).sort
              }
            end,
            creer_url: "/app/academy/contacts/new?#{{ q: q }.to_query}"
          }
        }
      end
    end

    # Les sous-onglets de « Annuaire », comme `academio/_nav`.
    def sous_onglets = AcademyActivitiesResource.sous_onglets(:contacts)

    private

    def envelopper(ctx)
      {
        academy_annuaire: {
          onglets: AcademyActivitiesResource.onglets,
          sous_onglets: sous_onglets,
          total: ctx.total,
          page: ctx.page,
          pages: ctx.pages,
          **yield
        }
      }
    end

    # La cellule « Contact » de la v1 (`academio/contacts/_identity`).
    def identite(contact)
      {
        id: contact.id,
        nom: contact.display_name,
        initiales: initiales(contact),
        organisation: contact.organisation?,
        ligne: contact.email.presence || contact.phone.presence,
        url: "/app/academy/contacts/#{contact.id}"
      }
    end

    # `ContactsHelper#contact_initials`.
    def initiales(contact)
      parts = contact.display_name.to_s.split(/[\s.@]+/).reject(&:blank?)
      (parts.first(2).map { |p| p[0] }.join.presence || "?").upcase
    end

    # `academio/contacts/_indicators` : le membre EFFECTIF (relié, sinon celui
    # qui porte l'e-mail du contact), membre de l'ASBL ou non, et le jour de sa
    # dernière visite.
    def indicateurs(ctx, contact)
      membre = contact.member || (contact.email.present? && ctx.membres_par_email[contact.email.downcase]) || nil
      {
        membre_asbl: membre ? ctx.membres_asbl.include?(membre.id) : false,
        derniere_visite: membre&.last_seen_at&.to_date&.iso8601
      }
    end

    # `AcademioHelper#academio_upcoming_session?`
    def a_venir?(projet)
      dernier = projet.academy_last_day
      dernier.nil? || dernier >= Date.current
    end

    def session_courte(projet)
      projet && {
        id: projet.id,
        nom: projet.name,
        url: AcademyActivitiesResource.lien_session(projet),
        du: projet.academy_first_day&.iso8601,
        au: projet.academy_last_day&.iso8601
      }
    end
  end
end
