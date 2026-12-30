module Academio
  # Refonte, étape 6 (2026-10-16) — PERSONNES › Lieux : les lieux de formation
  # du hub avec leur historique (sessions à venir, passées, la prochaine). Le
  # lieu lui-même se règle dans Réglages › Lieux ; ici, on le lit.
  class VenuesController < InterfaceController
    self.interface_key = "academio"

    include Academio::ContactsDirectory

    def index
      redirige_vers_react # les lieux de l'annuaire sont en React (`/app/academy/directory/venues`)
    end
  end
end
