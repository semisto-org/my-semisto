module Academio
  # Retour terrain du 2026-10-06 (Michael, pour Mohammad) — l'ANNUAIRE de l'Academy.
  #
  # Pas un second carnet d'adresses : ce sont les contacts du CRM du hub, ceux que
  # l'étiquette « academy » range ici (formateur·rices, lieux de formation,
  # partenaires). Un contact créé depuis Academy reçoit l'étiquette d'office — sinon
  # il n'apparaîtrait pas dans la liste où on vient de le créer. La fiche, l'édition
  # et les commentaires sont ceux de Contacto (ContactsManageable, une seule
  # implémentation) ; seule la LISTE est propre à Academy, parce qu'elle montre ce
  # que la coordination vient y chercher : membre de l'ASBL ou non, dernière visite
  # sur My Semisto, nombre de commentaires.
  class ContactsController < InterfaceController
    self.interface_key = "academio"

    include ContactsManageable
    include Academio::ContactsDirectory

    def index
      return redirige_vers_react # le Réseau Academy est en React (`/app/academy/annuaire/reseau`)

      base = current_hub.contacts.etiquetes(Contact::ACADEMY_TAG)
      @q = params[:q].to_s.strip
      @tags = current_hub.tags.where(id: ContactTag.where(contact_id: base.select(:id)).select(:tag_id))
                         .where.not("LOWER(tags.name) = ?", Contact::ACADEMY_TAG).order(:name)
      @tag = @tags.find_by(id: params[:tag_id]) if params[:tag_id].present?

      scope = base
      scope = scope.recherche_complete(@q) if @q.present?
      scope = scope.where(id: ContactTag.where(tag_id: @tag.id).select(:contact_id)) if @tag

      paginate_contacts(scope.includes(:member, :tags).tries_par_nom_affiche)
      chercher_hors_annuaire(base) if @q.present?
    end

    # La fiche, vue depuis Academy, porte l'historique de la personne : les
    # sessions suivies (statut, payé, dû, retours) et celles qu'elle anime.
    def show
      # `set_contact` (hub courant, 404 sinon) a déjà tourné. La fiche est en React
      # (`/app/academy/contacts/:id`), et l'édition aussi (voir `edit`).
      return redirige_vers_react(id: @contact.id)

      super
      @participations = people_history.participations([ @contact.id ])[@contact.id] || []
      @facilitations = people_history.facilitations([ @contact.id ])[@contact.id] || []
    end

    # « Modifier le contact » est en React (`/app/academy/contacts/:id/edit`) : mêmes champs, notes dans
    # l'éditeur riche (pièces comprises). `set_contact` (hub courant, 404 sinon) a déjà tourné.
    def edit
      return if redirige_vers_react(id: @contact.id)

      super
    end

    def new
      return redirige_vers_react # « Ajouter un contact » est en React (`/app/academy/contacts/new`)

      super
      @contact.tags = [ academy_tag ]
      @contact.tags << facilitator_tag if facilitator_form?
      preremplir(@contact, params[:q].to_s.strip)
    end

    # 2026-10-08 (Michael) — le contact cherché existe déjà dans le CRM, sans
    # l'étiquette : on le range dans l'annuaire plutôt que d'en créer un double.
    def add_to_academy
      contact = current_hub.contacts.find(params[:id])
      contact.ranger_dans_academy!
      redirect_to academio_contact_path(contact), notice: t("academio.contacts.added", name: contact.display_name)
    end

    def create
      super
      ensure_academy_tag!
    end

    def update
      super
      ensure_academy_tag!
    end

    private

    # 2026-10-08 (Michael) — « on ne le trouve pas dans l'annuaire, on le crée…
    # alors qu'il est peut-être déjà dans les contacts, sans l'étiquette ». La même
    # frappe cherche donc AUSSI dans tout le CRM du hub, hors annuaire : de quoi
    # reconnaître la personne (nom, e-mail ou téléphone) et la ranger en un clic.
    AUTRES_CONTACTS_MAX = 20

    def chercher_hors_annuaire(annuaire)
      autres = current_hub.contacts.where.not(id: annuaire.select(:id)).recherche_complete(@q)
      @autres_count = autres.count
      @autres_contacts = autres.includes(:tags).tries_par_nom_affiche.limit(AUTRES_CONTACTS_MAX).to_a
    end

    # Ce qu'on a cherché sans le trouver devient le début de la fiche : un e-mail,
    # un numéro, ou un « Prénom Nom ».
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

    # La fiche d'un contact s'ouvre depuis Academy s'il est de l'annuaire OU s'il
    # a participé à une activité (la liste des participants y mène aussi).
    def set_contact
      @contact = academy_contacts.find(params[:id])
    end

    def academy_contacts
      facilitator_ids = people_history.facilitations.keys
      current_hub.contacts.where(id: current_hub.contacts.etiquetes(Contact::ACADEMY_TAG).select(:id))
                 .or(current_hub.contacts.where(id: academy_participants.select(:contact_id)))
                 .or(current_hub.contacts.where(id: facilitator_ids))
    end

    # « Ajouter un·e formateur·rice » (Annuaire › Formateur·rices) ouvre ce
    # même formulaire, l'étiquette « formateur·rice » déjà posée.
    def facilitator_form?
      params[:role] == "facilitator"
    end
    helper_method :facilitator_form?

    def facilitator_tag
      current_hub.tags.where("LOWER(name) = ?", Contact::FACILITATOR_TAG).first ||
        current_hub.tags.create!(name: Contact::FACILITATOR_TAG)
    end

    def academy_tag
      current_hub.tags.where("LOWER(name) = ?", Contact::ACADEMY_TAG).first ||
        current_hub.tags.create!(name: Contact::ACADEMY_TAG)
    end

    # Après un enregistrement réussi seulement (le contact est persisté) : le
    # champ « Étiquettes » remplace la liste, si bien que retirer « academy » à la
    # main ferait disparaître le contact de l'annuaire d'où on l'édite.
    def ensure_academy_tag!
      return unless @contact&.persisted? && @contact.errors.empty?

      tag = academy_tag
      @contact.tags << tag unless @contact.tags.include?(tag)
    end
  end
end
