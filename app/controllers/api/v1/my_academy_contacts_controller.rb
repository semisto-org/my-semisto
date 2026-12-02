module Api
  module V1
    # v2 : la fiche d'un contact vue depuis l'Academy (`/app/academy/contacts/:id`),
    # son formulaire de création (« Nouveau contact », « Ajouter un·e
    # formateur·rice ») et son fil de commentaires.
    #
    # Jumeau de `::Academio::ContactsController` (show, new, create, comment) :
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

      # GET /my/academy/contacts/new : `Academio::ContactsController#new`, ce que
      # le formulaire porte à l'ouverture (étiquettes posées, `q` pré-rempli).
      def new
        formateur = params[:role] == "facilitator"
        contact = current_hub.contacts.new(kind: Contact::KINDS.include?(params[:kind]) ? params[:kind] : "person")
        preremplir(contact, params[:q].to_s.strip)
        etiquettes = [ Contact::ACADEMY_TAG ]
        etiquettes << Contact::FACILITATOR_TAG if formateur
        render json: AcademyContactResource.formulaire(contact, formateur: formateur, etiquettes: etiquettes,
                                                                etiquettes_du_hub: current_hub.tags.order(:name).pluck(:name))
      end

      # POST /my/academy/contacts : `Academio::ContactsController#create`.
      def create
        @contact = current_hub.contacts.new(contact_params)
        unless @contact.save
          return render_error("invalid", :unprocessable_content,
                              messages: @contact.errors.full_messages,
                              champs: @contact.errors.to_hash(true).transform_keys(&:to_s))
        end

        sync_associations!(@contact)
        @contact.ranger_dans_academy!
        render json: { contact: { id: @contact.id, nom: @contact.display_name, url: "/app/academy/contacts/#{@contact.id}" },
                       message: I18n.t("flash.contacts.created") }, status: :created
      end

      # POST /my/academy/contacts/:id/comments : `ContactsManageable#comment`.
      def comment
        contact = academy_contacts.find(params[:id])
        body = params.require(:body).to_s
        return render_error("invalid", :unprocessable_content, messages: [ I18n.t("errors.messages.blank") ]) if body.gsub(/<[^>]*>/, "").strip.empty?

        recording = contact.recording || contact.send(:ensure_recording) || contact.reload.recording
        mentioned = MentionParser.new(hub: current_hub, text: body,
                                      audience: recording.bucket.mentionable_users).users - [ Current.user ]
        commentaire = recording.comment!(creator: Current.user, body: body, mentioned: mentioned)
        render json: { commentaire: AcademyContactResource.commentaire(commentaire), message: I18n.t("flash.comments.added") },
               status: :created
      end

      private

      # Le périmètre de la fiche vue depuis l'Academy, celui de la v1.
      def academy_contacts
        current_hub.contacts.where(id: current_hub.contacts.etiquetes(Contact::ACADEMY_TAG).select(:id))
                   .or(current_hub.contacts.where(id: academy_participants.select(:contact_id)))
                   .or(current_hub.contacts.where(id: people_history.facilitations.keys))
      end

      # `Academio::ContactsController#preremplir` : un e-mail, un numéro, ou un
      # « Prénom Nom ».
      def preremplir(contact, texte)
        return if texte.blank?

        if texte.include?("@")
          contact.email = texte
        elsif Contact.chiffres_de_telephone(texte).present?
          contact.phone = texte
        else
          prenom, nom = texte.split(/\s+/, 2)
          contact.first_name = prenom
          contact.last_name = nom
        end
      end
    end
  end
end
