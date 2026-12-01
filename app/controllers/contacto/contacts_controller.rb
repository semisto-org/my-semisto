module Contacto
  # Phase 6.1 — la lentille CRM : mêmes contacts que l'écran Adminland, dans le
  # shell Contacto (grant-gated via InterfaceController, layout « interface »,
  # libellés FR). Logique partagée (ISC-206) via ContactsManageable — aucune
  # implémentation parallèle.
  class ContactsController < InterfaceController
    self.interface_key = "contacto"

    include ContactsManageable
  end
end
