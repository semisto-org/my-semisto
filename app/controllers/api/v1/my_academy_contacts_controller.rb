module Api
  module V1
    # v2 : la fiche d'un contact vue depuis l'Academy (`/app/academy/contacts/:id`),
    # son formulaire de création (« Nouveau contact », « Ajouter un·e
    # formateur·rice ») et son fil de commentaires.
    #
    # Jumeau de `::Academio::ContactsController` (show, new, create, edit,
    # update, comment) :
    # même garde (la lentille `academio`, scope `academio` relu à chaque requête),
    # même périmètre (`academy_contacts` : l'annuaire, les participant·es et les
    # formateur·rices ; tout autre contact du hub, ou d'un autre hub, est un 404),
    # même historique (`Academio::PeopleHistory`), même liste blanche d'écriture
    # (`ContactAttributesWritable`) et même étiquette « academy » posée d'office.
    # Ce que la lentille Academy ne fait pas en v1 ne se fait pas ici non plus :
    # ni suppression, ni fusion, ni prise d'identité, ni promotion en membre.
    class MyAcademyContactsController < Academio::BaseController
      include ::Academio::ContactsDirectory
      include ContactAttributesWritable
      include BookmarkGestures

      # Chaque n° valable part au registre (VIES, Recommand) : au-delà de 30
      # recherches par minute et par personne, c'est un script, pas une frappe.
      rate_limit to: 30, within: 1.minute, only: :tva, store: VatLookup::Cadence, name: "tva",
                 by: -> { Current.user&.id || request.remote_ip },
                 with: -> { render_error("rate_limited", :too_many_requests) }

      # GET /my/academy/contacts/:id : `Academio::ContactsController#show`.
      def show
        contact = academy_contacts.includes(:tags, :member).find(params[:id])
        render json: AcademyContactResource.fiche(
          contact,
          participations: people_history.participations([ contact.id ])[contact.id] || [],
          facilitations: people_history.facilitations([ contact.id ])[contact.id] || [],
          dans_le_perimetre: ->(ids) { academy_contacts.where(id: ids).pluck(:id).to_set }
        )
      end

      # GET /my/academy/contacts/vat?number=… : `VatLookupsController#show`, ce
      # qu'un n° de TVA dit d'une entreprise (VIES : nom et adresse du siège ;
      # Recommand : Peppol), pour remplir la fiche pendant la saisie. Données
      # publiques, en lecture seule, mises en cache une journée (`VatLookup`).
      # Un numéro mal formé est un 422 `invalid_vat_number`, comme en v1.
      def tva
        data = VatLookup.call(params[:number])
        return render_error("invalid_vat_number", :unprocessable_content) unless data

        render json: { vat_lookup: data }
      end

      # GET /my/academy/contacts/new : `Academio::ContactsController#new`, ce que
      # le formulaire porte à l'ouverture (étiquettes posées, `q` pré-rempli).
      def new
        trainer = params[:role] == "facilitator"
        contact = current_hub.contacts.new(kind: Contact::KINDS.include?(params[:kind]) ? params[:kind] : "person")
        preremplir(contact, params[:q].to_s.strip)
        # Les étiquettes telles que le hub les écrit (« Academy », « Formateur·rice »…),
        # trouvées sans tenir compte de la casse comme `academy_tag` en v1.
        labels = [ nom_d_etiquette(Contact::ACADEMY_TAG) ]
        labels << nom_d_etiquette(Contact::FACILITATOR_TAG) if trainer
        render json: AcademyContactResource.formulaire(contact, formateur: trainer, etiquettes: labels,
                                                                etiquettes_du_hub: current_hub.tags.order(:name).pluck(:name))
      end

      # POST /my/academy/contacts : `Academio::ContactsController#create`.
      def create
        @contact = current_hub.contacts.new(contact_params)
        aligner_les_etiquettes!
        # La fiche, ses étiquettes et « academy » : tout ou rien. Une étiquette
        # refusée ne laisse pas derrière elle un contact hors de l'annuaire.
        created = Contact.transaction do
          raise ActiveRecord::Rollback unless @contact.save

          sync_associations!(@contact)
          @contact.ranger_dans_academy!
          true
        end
        unless created
          return render_error("invalid", :unprocessable_content,
                              messages: @contact.errors.full_messages,
                              champs: @contact.errors.to_hash(true).transform_keys(&:to_s))
        end

        render json: { contact: { id: @contact.id, nom: @contact.display_name, url: "/app/academy/contacts/#{@contact.id}" },
                       message: I18n.t("flash.contacts.created") }, status: :created
      end

      # GET /my/academy/contacts/:id/edit : `Academio::ContactsController#edit`,
      # dans le même périmètre que la fiche.
      def edit
        @contact = academy_contacts.includes(:tags).find(params[:id])
        render json: AcademyContactResource.formulaire_edition(@contact, organisations: linkable_organisations.to_a,
                                                                         etiquettes_du_hub: current_hub.tags.order(:name).pluck(:name))
      end

      # PATCH /my/academy/contacts/:id : `Academio::ContactsController#update`
      # (`ContactsManageable#update` puis `ensure_academy_tag!`). Comme à la
      # création, tout ou rien : la fiche, ses étiquettes, ses organisations et
      # « academy », que le champ « Étiquettes » ne peut pas retirer.
      def update
        @contact = academy_contacts.find(params[:id])
        @contact.assign_attributes(contact_params)
        aligner_les_etiquettes!
        saved = Contact.transaction do
          raise ActiveRecord::Rollback unless @contact.save

          sync_associations!(@contact)
          @contact.ranger_dans_academy!
          true
        end
        unless saved
          return render_error("invalid", :unprocessable_content,
                              messages: @contact.errors.full_messages,
                              champs: @contact.errors.to_hash(true).transform_keys(&:to_s))
        end

        render json: { contact: { id: @contact.id, nom: @contact.display_name, url: "/app/academy/contacts/#{@contact.id}" },
                       message: I18n.t("flash.contacts.updated") }
      end

      # POST /my/academy/contacts/:id/comments : `ContactsManageable#comment`.
      def comment
        contact = academy_contacts.find(params[:id])
        body = params.require(:body).to_s
        return render_error("invalid", :unprocessable_content, messages: [ I18n.t("errors.messages.blank") ]) if body.gsub(/<[^>]*>/, "").strip.empty?

        recording = contact.recording || contact.send(:ensure_recording) || contact.reload.recording
        mentioned = MentionParser.new(hub: current_hub, text: body,
                                      audience: recording.mentionable_users).users - [ Current.user ]
        comment = recording.comment!(creator: Current.user, body: body, mentioned: mentioned)
        render json: { commentaire: AcademyContactResource.commentaire(comment), message: I18n.t("flash.comments.added") },
               status: :created
      end

      # My bookmark on the card. It sits on the contact's recording, like any other
      # element's, so it follows the card when two of them are merged.
      def bookmark = add_bookmark!(academy_contacts.find(params[:id]).recording_for_spine)
      def unbookmark = remove_bookmark!(academy_contacts.find(params[:id]).recording_for_spine)

      # Les notes gardent leurs fichiers joints (l'éditeur de l'écran) : gardés,
      # neufs (envoi direct) ou retirés, comme un message de projet. Le HTML d'une
      # pièce vue ailleurs (un autre hub) ne s'attache jamais par ce chemin.
      rescue_from ApiDirectUpload::Refused do |e|
        render_error(e.code, :unprocessable_content, field: "notes")
      end

      private

      def contact_params
        attributes = super
        exiger_corps_relisible!("notes_not_editable", "notes", attributes.key?(:notes), @contact.notes) if @contact&.persisted?
        if attributes[:notes].present?
          attributes[:notes] = CorpsRicheAvecPieces.resoudre(attributes[:notes].to_s, user: Current.user, hub: current_hub,
                                                            existants: CorpsRicheAvecPieces.sgids_de(@contact&.notes))
        end
        attributes
      end

      def nom_d_etiquette(name)
        current_hub.tags.where("LOWER(name) = ?", name.downcase).pick(:name) || name
      end

      # Le champ « Étiquettes » nomme une étiquette existante dans une autre casse
      # (« academy » pour « Academy ») : on reprend le nom du hub, sinon
      # `sync_associations!` tenterait d'en créer une seconde, que l'unicité refuse.
      def aligner_les_etiquettes!
        return unless params[:contact].respond_to?(:key?) && params[:contact].key?(:tag_list)

        names = params[:contact][:tag_list].to_s.split(",").map(&:strip).reject(&:blank?)
        existing = current_hub.tags.where("LOWER(name) IN (?)", names.map(&:downcase)).pluck(:name).index_by(&:downcase)
        params[:contact][:tag_list] = names.map { |n| existing[n.downcase] || n }.uniq.join(", ")
      end

      # `Academio::ContactsController#preremplir` : un e-mail, un numéro, ou un
      # « Prénom Nom ».
      def preremplir(contact, text)
        return if text.blank?

        if text.include?("@")
          contact.email = text
        elsif Contact.chiffres_de_telephone(text).present?
          contact.phone = text
        else
          first_name, name = text.split(/\s+/, 2)
          contact.first_name = first_name
          contact.last_name = name
        end
      end
    end
  end
end
