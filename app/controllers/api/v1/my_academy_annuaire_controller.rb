module Api
  module V1
    # v2 : l'onglet « Annuaire » de l'Academy en React (`/app/academy/directory/…`),
    # dans le hub courant : Participant·es, Formateur·rices, Lieux et Réseau Academy.
    #
    # Chaque liste lit EXACTEMENT ce que lit son écran v1, par le même concern
    # (`Academio::ContactsDirectory` : participants, pagination de 60, indicateurs
    # calculés en lot) : `Academio::ParticipantsController#index`,
    # `FacilitatorsController#index`, `VenuesController#index`,
    # `ContactsController#index` (avec sa recherche « hors annuaire ») et son
    # geste `add_to_academy`. La garde est celle de la lentille v1
    # (`InterfaceController`, `User#granted?("academio")`) : le scope `academio`
    # d'`Api::V1::Academio::BaseController`, relu à chaque requête.
    #
    # Les champs d'une personne sont ceux que la v1 affiche à la même personne,
    # rien de plus (voir `AcademyAnnuaireResource`).
    class MyAcademyAnnuaireController < Academio::BaseController
      include ::Academio::ContactsDirectory

      # Comme `Academio::ContactsController#chercher_hors_annuaire`.
      AUTRES_CONTACTS_MAX = 20

      # GET /my/academy/directory/participants : `Academio::ParticipantsController#index`.
      def participants
        types = current_hub.training_types.order(:name).to_a
        type = types.find { |t| t.id == params[:type_id].to_i } if params[:type_id].present?
        sessions = Project.preload_academy_session_bounds(academy_projects.to_a)
                          .sort_by { |s| [ -(s.academy_first_day || Date.new(0)).jd, s.name ] }
        session = sessions.find { |s| s.id == params[:session_id].to_i } if params[:session_id].present?
        q = params[:q].to_s.strip

        inscriptions = academy_participants.where.not(status: "cancelled")
        inscriptions = inscriptions.where(recordings: { bucket_id: academy_projects.where(training_type_id: type.id).select(:id) }) if type
        inscriptions = inscriptions.where(recordings: { bucket_id: session.id }) if session

        scope = current_hub.contacts.where(id: inscriptions.select(:contact_id))
        scope = scope.recherche_complete(q) if q.present?
        paginate_contacts(scope.includes(:member).tries_par_nom_affiche)

        rows = inscriptions.where(contact_id: @contacts.map(&:id))
                           .joins("JOIN projects ON projects.id = recordings.bucket_id AND recordings.bucket_type = 'Project'")
                           .order(Arel.sql("projects.starts_on DESC NULLS LAST, projects.name"))
                           .pluck("participants.contact_id", "projects.id")
        projets = Project.where(id: rows.map(&:second)).includes(tools: :root_recording).index_by(&:id)
        activites = rows.group_by(&:first).transform_values { |r| r.map { |_, id| projets[id] }.compact.uniq }

        render json: AcademyAnnuaireResource.participants(
          contexte, types: types, type: type, sessions: sessions, session: session, q: q,
                    activites: activites, resumes: people_history.summaries(@contacts.map(&:id))
        )
      end

      # GET /my/academy/directory/trainers : `Academio::FacilitatorsController#index`.
      def formateurs
        sessions = people_history.facilitations
        types = current_hub.training_types.order(:name).each_with_object(Hash.new { |h, k| h[k] = [] }) do |type, acc|
          type.trainer_ids.each { |id| acc[id] << type }
        end
        etiquetes = current_hub.contacts.etiquetes(Contact::ACADEMY_TAG).etiquetes(Contact::FACILITATOR_TAG).pluck(:id)
        ids = sessions.keys | types.keys | etiquetes
        paginate_contacts(current_hub.contacts.where(id: ids).includes(:member).tries_par_nom_affiche)

        render json: AcademyAnnuaireResource.formateurs(contexte, sessions: sessions, types: types)
      end

      # GET /my/academy/directory/venues : `Academio::VenuesController#index`.
      def lieux
        lieux = current_hub.training_locations.order(:name).to_a
        sessions = accessible_projects.where(kind: "academy", is_template: false, status: %w[active archived])
                                      .where(training_location_id: lieux.map(&:id))
                                      .includes(:training_type).to_a
                                      .then { |liste| Project.preload_academy_session_bounds(liste) }
                                      .group_by(&:training_location_id)

        render json: AcademyAnnuaireResource.lieux(lieux: lieux, sessions: sessions)
      end

      # GET /my/academy/directory/network : `Academio::ContactsController#index`.
      def reseau
        base = current_hub.contacts.etiquetes(Contact::ACADEMY_TAG)
        q = params[:q].to_s.strip
        etiquettes = current_hub.tags.where(id: ContactTag.where(contact_id: base.select(:id)).select(:tag_id))
                                .where.not("LOWER(tags.name) = ?", Contact::ACADEMY_TAG).order(:name).to_a
        etiquette = etiquettes.find { |t| t.id == params[:tag_id].to_i } if params[:tag_id].present?

        scope = base
        scope = scope.recherche_complete(q) if q.present?
        scope = scope.where(id: ContactTag.where(tag_id: etiquette.id).select(:contact_id)) if etiquette
        paginate_contacts(scope.includes(:member, :tags).tries_par_nom_affiche)

        ailleurs = nil
        if q.present?
          autres = current_hub.contacts.where.not(id: base.select(:id)).recherche_complete(q)
          ailleurs = { total: autres.count, contacts: autres.includes(:tags).tries_par_nom_affiche.limit(AUTRES_CONTACTS_MAX).to_a }
        end

        render json: AcademyAnnuaireResource.reseau(contexte, q: q, etiquettes: etiquettes, etiquette: etiquette, ailleurs: ailleurs)
      end

      # POST /my/academy/directory/network/{id}/add, comme `Academio::ContactsController#add_to_academy` :
      # un contact du CRM du hub, trouvé par la recherche, entre dans le Réseau Academy.
      def ajouter_au_reseau
        contact = current_hub.contacts.find(params[:id])
        contact.ranger_dans_academy!
        render json: { contact: { id: contact.id, nom: contact.display_name },
                       message: I18n.t("academio.contacts.added", name: contact.display_name) }
      end

      private

      # Ce que le concern a posé pour la page : les contacts, la pagination et
      # les indicateurs de ligne.
      def contexte
        AcademyAnnuaireResource::Contexte.new(
          contacts: @contacts, total: @total_count, page: @page, pages: @pages,
          membres_par_email: @members_by_email, membres_asbl: @asbl_member_ids, commentaires: @comments_by_contact
        )
      end
    end
  end
end
