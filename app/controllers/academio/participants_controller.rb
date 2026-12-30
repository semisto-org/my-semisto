module Academio
  # 2026-10-06 — la liste de TOUTES les personnes inscrites à une activité de
  # l'Academy, une ligne par personne (et non par inscription : quelqu'un qui a
  # suivi trois formations est une personne, pas trois lignes). Filtre par type
  # d'activité et par session, recherche dans tous les champs texte du contact. Une inscription
  # annulée ne fait pas d'une personne une participante.
  class ParticipantsController < InterfaceController
    self.interface_key = "academio"

    include Academio::ContactsDirectory

    def index
      redirige_vers_react # les participant·es sont en React (`/app/academy/directory`)
    end
  end
end
