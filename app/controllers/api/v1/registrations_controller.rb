module Api
  module V1
    # Lets the public website register a participant via the private API:
    # finds/creates the hub Contact (by email) and creates a Participant
    # (source: "form") under the given ParticipantList.
    class RegistrationsController < BaseController
      def create
        list = Recording.in_hub(current_hub).where(recordable_type: "ParticipantList").find(params.require(:participant_list_id))
        p = params.require(:registration).permit(:first_name, :last_name, :email, :participant_category_id, :status)

        contact = current_hub.contacts.people.find_or_initialize_by(email: p[:email].presence)
        contact.assign_attributes(kind: "person", first_name: p[:first_name], last_name: p[:last_name])
        contact.save!

        category = nil
        if p[:participant_category_id].present?
          category = Recording.in_hub(current_hub).where(recordable_type: "ParticipantCategory").find(p[:participant_category_id]).recordable
        end

        recording = Recording.compose!(
          bucket: list.bucket, creator: Current.user, parent: list,
          recordable: Participant.new(contact: contact, participant_category: category,
                                      status: p[:status].presence || "registered", source: "form"),
          title: contact.display_name
        )
        recording.record_event!(actor: Current.user, action: "registered")
        NewRegistrationAlertJob.perform_later(recording.id)

        render json: {
          recording_id: recording.id,
          participant_id: recording.recordable_id,
          status: recording.recordable.status,
          contact: { id: contact.id, name: contact.civil_name, email: contact.email } # #1176 (ISC-1104) — contrat API : casse civile
        }, status: :created
      end
    end
  end
end
