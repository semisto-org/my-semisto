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
      redirige_vers_react # le Réseau Academy est en React (`/app/academy/annuaire/reseau`)
    end

    # La fiche, vue depuis Academy, porte l'historique de la personne : les
    # sessions suivies (statut, payé, dû, retours) et celles qu'elle anime.
    def show
      # `set_contact` (hub courant, 404 sinon) a déjà tourné. La fiche est en React
      # (`/app/academy/contacts/:id`), et l'édition aussi (voir `edit`).
      redirige_vers_react(id: @contact.id)
    end

    # « Modifier le contact » est en React (`/app/academy/contacts/:id/edit`) : mêmes champs, notes dans
    # l'éditeur riche (pièces comprises). `set_contact` (hub courant, 404 sinon) a déjà tourné.
    def edit
      redirige_vers_react(id: @contact.id)
    end

    def new
      redirige_vers_react # « Ajouter un contact » est en React (`/app/academy/contacts/new`)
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
