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
      return redirige_vers_react # les formateur·rices sont en React (`/app/academy/annuaire/formateurs`)

      @sessions_by_contact = people_history.facilitations
      @types_by_contact = current_hub.training_types.order(:name).each_with_object(Hash.new { |h, k| h[k] = [] }) do |type, acc|
        type.trainer_ids.each { |id| acc[id] << type }
      end
      tagged = current_hub.contacts.etiquetes(Contact::ACADEMY_TAG).etiquetes(Contact::FACILITATOR_TAG).pluck(:id)
      ids = @sessions_by_contact.keys | @types_by_contact.keys | tagged
      paginate_contacts(current_hub.contacts.where(id: ids).includes(:member).tries_par_nom_affiche)
    end
  end
end
