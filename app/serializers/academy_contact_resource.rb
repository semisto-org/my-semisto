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

    # dans_le_perimetre : ids => Set des ids que la fiche Academy peut ouvrir
    # (une organisation liée hors de l'annuaire n'a pas de fiche ici).
    def fiche(contact, participations:, facilitations:, dans_le_perimetre:)
      personne = contact.person?
      liees = personne ? contact.linked_organisations.order(:organisation_name).to_a : contact.linked_people.order(:last_name, :first_name).to_a
      ouvrables = dans_le_perimetre.call(liees.map(&:id))
      recording = contact.recording

      {
        academy_contact: {
          onglets: AcademyActivitiesResource.onglets,
          contact: {
            id: contact.id,
            nom: contact.display_name,
            initiales: initiales(contact),
            organisation: contact.organisation?,
            email: contact.email.presence,
            telephone: contact.phone.presence,
            tva: contact.vat_number.presence,
            linkedin: personne ? UrlWeb.sure(contact.linkedin_url) : nil, # durcissement : http(s) seulement, l'écran en fait un lien
            region: personne ? contact.region.presence : nil,
            derniere_visite: personne ? derniere_visite(contact) : nil,
            stage: stage(contact),
            adhesion_declinee: adhesion_declinee(contact),
            etiquettes: contact.tags.map(&:name).sort_by(&:downcase),
            liees: {
              titre: I18n.t(personne ? "ui.organisations_liees" : "ui.personnes_liees"),
              contacts: liees.map { |c| { id: c.id, nom: c.display_name, url: ouvrables.include?(c.id) ? "/app/academy/contacts/#{c.id}" : nil } }
            },
            notes_html: html(contact.notes, "h1" => "h3", "h2" => "h3"),
            modifier_url: "/app/academy/contacts/#{contact.id}/edit"
          },
          historique: {
            suivies: participations.map { |pa| participation(pa) },
            animees: facilitations.map do |projet|
              { id: projet.id, nom: projet.name, url: AcademyActivitiesResource.lien_session(projet),
                du: projet.academy_first_day&.iso8601, au: projet.academy_last_day&.iso8601 }
            end
          },
          bookmarked: recording ? recording.bookmarked?(Current.user) : false,
          commentable: recording.present?,
          commentaires: recording ? recording.comments.includes(:creator, :recordable).map { |c| commentaire(c) } : [],
          activite: recording ? recording.events.recent.includes(:actor).limit(20).map { |e| evenement(e) } : []
        }
      }
    end

    def formulaire(contact, formateur:, etiquettes:, etiquettes_du_hub:)
      {
        academy_contact_form: {
          onglets: AcademyActivitiesResource.onglets,
          titre: I18n.t(formateur ? "academio.people.new_facilitator" : "academio.contacts.new"),
          role: formateur ? "facilitator" : nil,
          aide: I18n.t(formateur ? "academio.people.new_facilitator_hint" : "academio.contacts.new_hint"),
          retour: formateur ? { libelle: I18n.t("academio.subtabs.facilitators"), url: "/app/academy/directory/trainers" }
                            : { libelle: I18n.t("academio.subtabs.directory"), url: "/app/academy/directory/network" },
          valeurs: {
            kind: contact.kind,
            organisation_name: contact.organisation_name.to_s,
            first_name: contact.first_name.to_s,
            last_name: contact.last_name.to_s,
            email: contact.email.to_s,
            phone: contact.phone.to_s,
            tag_list: etiquettes.join(", ")
          },
          etiquettes_du_hub: etiquettes_du_hub
        }
      }
    end

    # `Academio::ContactsController#edit` (`contacts/_form`) : tous les champs
    # pré-remplis, les étiquettes du contact, ses organisations liées et celles
    # qu'on peut lier (une personne seulement), les notes en HTML.
    def formulaire_edition(contact, organisations:, etiquettes_du_hub:)
      personne = contact.person?
      {
        academy_contact_form: {
          onglets: AcademyActivitiesResource.onglets,
          titre: I18n.t("ui.modifier_le_contact"),
          role: nil,
          aide: "",
          retour: { libelle: contact.display_name, url: "/app/academy/contacts/#{contact.id}" },
          contact_id: contact.id,
          valeurs: {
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
          notes_editable: EditeurRiche.relisible_avec_pieces?(contact.notes),
          notes_source_html: (CorpsRicheAvecPieces.source_html(contact.notes) if EditeurRiche.relisible_avec_pieces?(contact.notes)),
          organisations: personne ? organisations.map { |o| { id: o.id, nom: o.display_name } } : [],
          organisations_liees: personne ? contact.linked_organisations.pluck(:id) : [],
          etiquettes_du_hub: etiquettes_du_hub
        }
      }
    end

    def commentaire(rec)
      {
        id: rec.id,
        auteur: rec.creator && { id: rec.creator.id, nom: rec.creator.display_name },
        cree_le: rec.created_at.iso8601,
        body_html: html(rec.recordable.body, "h1" => "h3", "h2" => "h3")
      }
    end

    # Les pièces que la fiche Contacts (`ContactFicheResource`) partage avec
    # celle-ci : la même lecture, écrite une fois.

    def participation(pa)
      plan = pa.payment_plan
      {
        session: { id: pa.project.id, nom: pa.project.name, url: AcademyActivitiesResource.lien_session(pa.project) },
        du: pa.project.academy_first_day&.iso8601,
        au: pa.project.academy_last_day&.iso8601,
        statut: pa.status,
        statut_libelle: I18n.t("academio.people.history.status.#{pa.status}", default: pa.status),
        retours: pa.feedbacks,
        paye_cents: pa.paid_cents,
        reste_cents: pa.due_cents,
        echeancier: plan && plan.payment_installments.map { |inst| echeance(inst) },
        # « Gérer dans la formation » (un échéancier existe) ou « Proposer un
        # échéancier » (il reste dû) : la ligne de l'inscription, « Encaisser »
        # déplié, dans l'écran v2 de la session (`academio_collect_path`).
        encaisser_url: (plan || pa.due_cents.positive?) ? encaisser_url(pa) : nil
      }
    end

    def echeance(inst)
      etat = inst.state(Date.current)
      {
        id: inst.id,
        montant_cents: inst.amount_cents,
        echeance: inst.due_on&.iso8601,
        libelle: inst.label.presence,
        etat: etat.to_s,
        etat_libelle: etat == :partial ? I18n.t("echeancier.state.partial", amount: euros(inst.remaining_cents)) : I18n.t("echeancier.state.#{etat}")
      }
    end

    # `AcademioHelper#academio_collect_path`.
    def encaisser_url(pa)
      racine = pa.project.training_root
      return Academio::LiensReact.projet(pa.project.id) unless racine

      Academio::LiensReact.session(racine.id) + "?collect=#{pa.recording.id}"
    end

    def evenement(e)
      { id: e.id, acteur: e.actor&.display_name, action: I18n.t("ui.action_#{e.action}", default: e.action), le: e.created_at.iso8601 }
    end

    # `contacts/_last_seen` : la plus récente des deux traces, « Jamais » pour
    # qui a un accès sans être jamais venu ; rien du tout sans accès.
    def derniere_visite(contact)
      membre = membre_effectif(contact)
      return nil unless membre

      vu = [ membre.last_seen_at, membre.user&.last_seen_at ].compact.max
      if vu
        { le: vu.iso8601, libelle: I18n.t("ui.contacts_last_seen_ago", time: time_ago_in_words(vu)) }
      elsif membre.user.present? || membre.portal_reachable?
        { le: nil, libelle: I18n.t("ui.contacts_last_seen_never") }
      end
    end

    def stage(contact)
      return nil unless contact.internship_invited?

      membre = contact.member
      if membre&.internship_available?
        I18n.t("internships.contact.status_available", date: I18n.l(membre.internship_available_since.to_date, format: "%-d %b %Y"))
      else
        I18n.t("internships.contact.status_invited")
      end
    end

    # Epic #355 (P4) : le choix le plus récent d'une inscription par formulaire,
    # effacé si la personne est devenue membre entre-temps.
    def adhesion_declinee(contact)
      choix = contact.participants.where(source: "form").order(:created_at).last
      return nil if choix.nil? || choix.membership_opt_in?
      return nil if contact.member&.member_enrollments&.exists?(hub: contact.hub)

      I18n.t("ui.adhesion_declinee_le", date: I18n.l(choix.created_at.to_date, format: "%-d %b %Y"))
    end

    def membre_effectif(contact)
      contact.member || (contact.email.present? ? Member.find_by_any_email(contact.email.downcase) : nil)
    end

    def initiales(contact)
      parts = contact.display_name.to_s.split(/[\s.@]+/).reject(&:blank?)
      (parts.first(2).map { |p| p[0] }.join.presence || "?").upcase
    end

    def euros(cents) = ActiveSupport::NumberHelper.number_to_currency(cents / 100.0, unit: "€", format: "%n %u", separator: ",", delimiter: " ")

    # Le rendu d'ActionText, assaini ; les titres descendent sous ceux de la page.
    def html(rich_text, titres = {})
      return nil if rich_text.blank? || rich_text.body.blank?

      fragment = Nokogiri::HTML5.fragment(rich_text.to_s)
      titres.each { |de, vers| fragment.css(de).each { _1.name = vers } }
      fragment.to_html
    end

    private :echeance, :encaisser_url, :membre_effectif, :euros
  end
end
