module Contacto
  # Phase 6.1 — la lentille CRM : mêmes contacts que l'écran Adminland, dans le
  # shell Contacto (grant-gated via InterfaceController, layout « interface »,
  # libellés FR). Logique partagée (ISC-206) via ContactsManageable — aucune
  # implémentation parallèle.
  class ContactsController < InterfaceController
    self.interface_key = "contacto"

    include ContactsManageable

    # La liste, la fiche, « Nouveau contact » et « Modifier » sont en React (`/app/contacts`),
    # après la garde de la lentille et la recherche du contact dans le hub courant
    # (`set_contact`). « Modifier » ne redirige que si les notes tiennent dans l'éditeur de
    # l'app (`RichEditor.readable_back_with_attachments?`, le même motif que `notes_editable` de la
    # fiche React : sinon elle renverrait ici, `edition_v1`, et ce serait une boucle).
    # `?ancienne=1` garde la page v1 servie : c'est celle que mesurent les sondes de la lentille.
    def index = redirects_to_react
    def show = redirects_to_react(id: @contact.id)
    def new = redirects_to_react

    def edit
      return if params[:ancienne].blank? && RichEditor.readable_back_with_attachments?(@contact.notes) && redirects_to_react(id: @contact.id)

      super
    end
  end
end
