module Academio
  # Refonte, étape 6 (2026-10-16) — PERSONNES › Formateur·rices : qui anime les
  # sessions de l'Academy, ce qui l'attend et ce qu'il·elle a déjà animé. Une
  # personne y figure dès qu'une session la nomme (`Project#facilitator_ids`)
  # ou qu'un type d'activité la propose (`TrainingType#trainer_ids`), ou encore
  # dès qu'elle porte l'étiquette « formateur·rice » dans le Réseau Academy.
  class FacilitatorsController < InterfaceController
    self.interface_key = "academio"

    include Academio::ContactsDirectory

    def index
      redirige_vers_react # les formateur·rices sont en React (`/app/academy/annuaire/formateurs`)
    end
  end
end
