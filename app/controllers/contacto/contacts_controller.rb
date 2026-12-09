module Contacto
  # Phase 6.1 — la lentille CRM : mêmes contacts que l'écran Adminland, dans le
  # shell Contacto (grant-gated via InterfaceController, layout « interface »,
  # libellés FR). Logique partagée (ISC-206) via ContactsManageable — aucune
  # implémentation parallèle.
  class ContactsController < InterfaceController
    self.interface_key = "contacto"

    include ContactsManageable

    # La liste, la fiche et « Nouveau contact » sont en React (`/app/contacts`),
    # après la garde de la lentille et la recherche du contact dans le hub courant
    # (`set_contact`). L'édition reste ici : l'écran React y renvoie quand les notes
    # portent des pièces jointes (`edition_v1`).
    def index = redirige_vers_react
    def show = redirige_vers_react(id: @contact.id)
    def new = redirige_vers_react
  end
end
