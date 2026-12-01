module Api
  module V1
    module Participants
      # Parité — corriger les COORDONNÉES du contact d'une inscription, jumeau de
      # `Participants::ContactsController#update` (#1016, ISC-852).
      #
      # Le contact modifiable est celui du PARTICIPANT ouvert au porteur du jeton,
      # jamais un `contact_id` porté par la requête ; et l'écriture se demande
      # explicitement sur le projet de l'inscription (le contact vit dans le CRM du
      # hub, la garde de spine ne le voit pas passer). Coordonnées seulement
      # (`ContactAttributesWritable::COORDINATE_FIELDS`), tracées dans l'historique
      # du contact par `Contact#update_coordinates`, comme à l'écran.
      class ContactController < TrainingToolController
        def update
          recording = find_writable!("Participant", params[:participant_id])
          contact = recording.recordable.contact

          if contact.update_coordinates(params.permit(*ContactAttributesWritable::COORDINATE_FIELDS),
                                        actor: Current.user, source: "academio.registration")
            render json: { contact: serialize(contact) }
          else
            twin = contact.email_twin_in_hub
            render_error("invalid", :unprocessable_content,
                         messages: contact.errors.full_messages, duplicate_contact_id: twin&.id)
          end
        end

        private

        def serialize(contact)
          {
            id: contact.id, first_name: contact.first_name, last_name: contact.last_name,
            email: contact.email, phone: contact.phone, region: contact.region
          }
        end
      end
    end
  end
end
