module Api
  module V1
    # v2 : la lentille Contacts en React (`/app/contacts`).
    #
    #   GET    /my/contacts                 la liste, comme `Contacto::ContactsController#index` (C1)
    #   GET    /my/contacts/export          la même liste en CSV, tout le filtre (C1)
    #   GET    /my/contacts/:id             la fiche, comme `#show` (C2)
    #   GET    /my/contacts/nouveau         le formulaire de création, comme `#new`
    #   GET    /my/contacts/:id/modifier    le formulaire de modification, comme `#edit`
    #   POST   /my/contacts                 créer, comme `#create`
    #   PATCH  /my/contacts/:id             modifier, comme `#update`
    #   DELETE /my/contacts/:id             supprimer, comme `#destroy`
    #   DELETE /my/contacts/:id/emails/:id  retirer une autre adresse
    #   POST   /my/contacts/:id/comments    commenter, comme `#comment`
    #   GET    /my/contacts/tva?numero=     ce que le registre TVA dit d'un numéro (`/vat_lookup`)
    #   GET    /my/contacts/doublons        les groupes de doublons (C3, `Contacto::DoublonsController#index`)
    #   GET    /my/contacts/fusion          le choix et la comparaison (C3, `Contacto::MergesController#new`)
    #   POST   /my/contacts/fusion          une fiche gardée absorbe une ou plusieurs fiches (C3)
    #
    # LA GARDE EST CELLE DE LA v1 : le scope `contacto`, croisé avec le grant
    # Contacto du hub à chaque requête. Tout se lit et s'écrit dans le hub
    # courant ; un contact d'un autre hub est un 404. Une ligne ou une fiche
    # porte ce que l'écran v1 montre à la même personne, rien de plus
    # (`ContactsListe`, `ContactFicheResource`) ; l'écriture passe par la même
    # liste blanche que la v1 (`ContactAttributesWritable`).
    class MyContactsController < BaseController
      include ContactAttributesWritable
      include BookmarkGestures

      before_action { require_scope!(:contacto) }

      # Chaque n° valable part au registre (VIES, Recommand) : au-delà de 30
      # recherches par minute et par personne, c'est un script, pas une frappe.
      rate_limit to: 30, within: 1.minute, only: :tva, store: VatLookup::Cadence, name: "tva",
                 by: -> { Current.user&.id || request.remote_ip },
                 with: -> { render_error("rate_limited", :too_many_requests) }

      # Un export lit tout le filtre d'un coup : 10 par minute et par personne.
      rate_limit to: 10, within: 1.minute, only: :export, store: ContactsListe::Cadence, name: "export",
                 by: -> { Current.user&.id || request.remote_ip },
                 with: -> { render_error("rate_limited", :too_many_requests) }

      def index
        render json: { contacts_liste: liste.as_json }
      end

      # Au-delà de `ContactsListe.export_max` lignes, l'export est refusé : on
      # affine le filtre (l'écran le dit avant même le clic).
      def export
        unless liste.exportable?
          return render_error("export_trop_grand", :unprocessable_content,
                              messages: [ I18n.t("api_contacts.export_trop_grand", max: ActiveSupport::NumberHelper.number_to_delimited(ContactsListe.export_max, delimiter: " ")) ])
        end

        send_data liste.to_csv, filename: liste.nom_fichier, type: "text/csv; charset=utf-8", disposition: "attachment"
      end

      def show
        contact = current_hub.contacts.includes(:tags, :member).find(params[:id])
        admin = Current.user.memberships.exists?(hub: current_hub, role: "admin")
        render json: ContactFicheResource.fiche(contact, academy: historique_academy(contact), admin: admin)
      end

      def new
        @contact = current_hub.contacts.new(kind: Contact::KINDS.include?(params[:kind]) ? params[:kind] : "person")
        render json: ContactFicheResource.formulaire(@contact, organisations: [], etiquettes_du_hub: etiquettes_du_hub)
      end

      def edit
        @contact = current_hub.contacts.includes(:tags).find(params[:id])
        render json: ContactFicheResource.formulaire(@contact, organisations: linkable_organisations.to_a, etiquettes_du_hub: etiquettes_du_hub)
      end

      def create
        @contact = current_hub.contacts.new(contact_params)
        enregistrer(:created, :created)
      end

      def update
        @contact = current_hub.contacts.find(params[:id])
        @contact.assign_attributes(contact_params)
        enregistrer(:updated, :ok)
      end

      # Comme l'écran : la fiche est SUPPRIMÉE (`Contact#destroy`).
      def destroy
        contact = current_hub.contacts.find(params[:id])
        unless contact.destroy
          return render_error("invalid", :unprocessable_content, messages: contact.errors.full_messages)
        end

        render json: { message: I18n.t("flash.contacts.deleted") }
      end

      # Une autre adresse de la fiche (`ContactEmail`) ; la principale se corrige dans le formulaire.
      def remove_email
        contact = current_hub.contacts.find(params[:id])
        contact.other_emails.find(params[:email_id]).destroy!
        contact.recording_for_spine&.record_event!(actor: Current.user, action: "updated", details: { "fields" => [ "email" ], "source" => "contacto" })
        head :no_content
      end

      # `ContactsManageable#comment` : le fil du Recording du contact.
      def comment
        contact = current_hub.contacts.find(params[:id])
        body = params.require(:body).to_s
        return render_error("invalid", :unprocessable_content, messages: [ I18n.t("errors.messages.blank") ]) if body.gsub(/<[^>]*>/, "").strip.empty?

        recording = contact.recording || contact.send(:ensure_recording) || contact.reload.recording
        mentioned = MentionParser.new(hub: current_hub, text: body,
                                      audience: recording.mentionable_users).users - [ Current.user ]
        commentaire = recording.comment!(creator: Current.user, body: body, mentioned: mentioned)
        render json: { commentaire: AcademyContactResource.commentaire(commentaire), message: I18n.t("flash.comments.added") },
               status: :created
      end

      # `VatLookupsController#show` : données publiques, en lecture seule.
      def tva
        data = VatLookup.call(params[:numero])
        return render_error("invalid_vat_number", :unprocessable_content) unless data

        render json: { vat_lookup: data }
      end

      def doublons
        render json: { contacts_doublons: fusion.doublons_json }
      end

      def comparaison
        render json: { contacts_fusion: fusion.comparaison_json(contact_id: params[:contact_id].presence, q: params[:q]) }
      end

      # Définitif, et tout ou rien : la confirmation se demande à l'écran, avant
      # l'appel. Même garde que la v1 : la lentille Contacto du hub, rien de plus.
      def fusionner
        gardee, noms = fusion.fusionner!(garder_id: params.require(:garder_id), absorber_ids: params[:absorber_ids], actor: Current.user)
        render json: {
          message: I18n.t("contacto_doublons.fusionnes", count: noms.size, nom: gardee.display_name),
          absorbees: noms,
          gardee: fusion.fiche(gardee, ContactDoublons.liens_par_contact([ gardee.id ])[gardee.id])
        }
      rescue ContactsFusion::RienACocher
        render_error("nothing_to_merge", :unprocessable_content, message: I18n.t("contacts_fusion.rien_coche"))
      rescue Contact::MergeError => e
        render_error("merge_refused", :unprocessable_content, message: e.message)
      end

      # The logo of an organisation (`OrganisationLogo`): search it on the website
      # now, the person is waiting for it ; send a picture ; remove it.
      rate_limit to: 20, within: 1.minute, only: %i[search_logo update_logo], store: ContactsListe::Cadence, name: "logo",
                 by: -> { Current.user&.id || request.remote_ip },
                 with: -> { render_error("rate_limited", :too_many_requests) }

      def search_logo
        contact = organisation
        return render_error("no_website", :unprocessable_content) unless OrganisationLogo.site_for(contact)
        return render_error("logo_not_found", :unprocessable_content) unless OrganisationLogo.search!(contact)

        render_logo(contact)
      end

      def update_logo
        contact = organisation
        blob = ApiDirectUpload.blob_for!(params.require(:signed_id), user: Current.user, hub: current_hub)
        return render_error("too_large", :unprocessable_content) if blob.byte_size > 10.megabytes

        OrganisationLogo.choose!(contact, blob.download)
        blob.purge_later
        render_logo(contact)
      rescue OrganisationLogo::Unreadable
        render_error("unreadable_image", :unprocessable_content)
      end

      def remove_logo
        contact = organisation
        OrganisationLogo.remove!(contact)
        render_logo(contact)
      end

      # My bookmark on the card. It sits on the contact's recording, like any other
      # element's, so it follows the card when two of them are merged.
      def bookmark = add_bookmark!(current_hub.contacts.find(params[:id]).recording_for_spine)
      def unbookmark = remove_bookmark!(current_hub.contacts.find(params[:id]).recording_for_spine)

      # Les notes gardent leurs fichiers joints (l'éditeur de l'écran) : gardés,
      # neufs (envoi direct) ou retirés, comme un message de projet. Le HTML d'une
      # pièce vue ailleurs (un autre hub) ne s'attache jamais par ce chemin.
      rescue_from ApiDirectUpload::Refused do |e|
        render_error(e.code, :unprocessable_content, field: "notes")
      end

      private

      def organisation = current_hub.contacts.organisations.find(params[:id])

      def render_logo(contact) = render(json: { logo_url: OrganisationLogo.url(contact.reload) })

      def contact_params
        attributs = super
        exiger_corps_relisible!("notes_not_editable", "notes", attributs.key?(:notes), @contact.notes) if @contact&.persisted?
        if attributs[:notes].present?
          attributs[:notes] = CorpsRicheAvecPieces.resoudre(attributs[:notes].to_s, user: Current.user, hub: current_hub,
                                                            existants: CorpsRicheAvecPieces.sgids_de(@contact&.notes))
        end
        attributs
      end

      def fusion
        @fusion ||= ContactsFusion.new(hub: Current.hub)
      end

      def liste
        @liste ||= ContactsListe.new(hub: Current.hub, user: Current.user, params: params)
      end

      def etiquettes_du_hub = current_hub.tags.order(:name).pluck(:name)

      # La fiche, ses étiquettes et ses organisations : tout ou rien.
      def enregistrer(message, statut)
        aligner_les_etiquettes!
        ok = Contact.transaction do
          raise ActiveRecord::Rollback unless @contact.save

          sync_associations!(@contact)
          true
        end
        unless ok
          return render_error("invalid", :unprocessable_content,
                              messages: @contact.errors.full_messages,
                              champs: @contact.errors.to_hash(true).transform_keys(&:to_s))
        end

        render json: { contact: { id: @contact.id, nom: @contact.display_name, url: "/app/contacts/#{@contact.id}" },
                       message: I18n.t("flash.contacts.#{message}") }, status: statut
      end

      # Une étiquette nommée dans une autre casse (« academy » pour « Academy »)
      # reprend le nom du hub, sinon `sync_associations!` en créerait une seconde.
      def aligner_les_etiquettes!
        return unless params[:contact].respond_to?(:key?) && params[:contact].key?(:tag_list)

        noms = params[:contact][:tag_list].to_s.split(",").map(&:strip).reject(&:blank?)
        existants = current_hub.tags.where("LOWER(name) IN (?)", noms.map(&:downcase)).pluck(:name).index_by(&:downcase)
        params[:contact][:tag_list] = noms.map { |n| existants[n.downcase] || n }.uniq.join(", ")
      end

      # L'historique Academy de la personne (sessions suivies et animées), pour
      # qui a AUSSI la lentille Academy : la fiche Academy le lui montre déjà.
      def historique_academy(contact)
        return nil unless @current_api_token.scope?(:academio, Current.hub)

        histoire = ::Academio::PeopleHistory.new(accessible_projects.where(kind: "academy", is_template: false, status: %w[active archived]))
        { participations: histoire.participations([ contact.id ])[contact.id] || [],
          facilitations: histoire.facilitations([ contact.id ])[contact.id] || [] }
      end
    end
  end
end
