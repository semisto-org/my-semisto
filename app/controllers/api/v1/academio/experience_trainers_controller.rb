module Api
  module V1
    module Academio
      # Semisto Experience (2026-10-07) — les FORMATEURS INVITÉS et leur lien
      # personnel, jumeaux de `::Academio::ExperienceTrainersController`.
      class ExperienceTrainersController < BaseController
        def index
          trainers = Current.hub.experience_trainers.includes(:contact).sort_by { |t| t.name.to_s.downcase }
          render json: { experience_trainers: trainers.map { |t| serialize(t) } }
        end

        # contact_id (un contact du hub) OU first_name/last_name/email (une
        # personne nouvelle ; une adresse déjà connue reprend son contact).
        def create
          contact = params[:contact_id].present? ? Current.hub.contacts.find(params[:contact_id]) : new_contact!
          trainer = ExperienceTrainer.for_contact!(hub: Current.hub, contact: contact, invited_by: Current.user)
          render json: { experience_trainer: serialize(trainer) }, status: :created
        end

        def send_invitation
          trainer = find_trainer
          return render_error("trainer_without_email", :unprocessable_entity) if trainer.email.blank?

          ExperienceMailer.invitation(trainer).deliver_later
          trainer.update!(invitation_sent_at: Time.current)
          render json: { experience_trainer: serialize(trainer) }
        end

        def regenerate_link
          trainer = find_trainer
          trainer.regenerate_token
          render json: { experience_trainer: serialize(trainer) }
        end

        private

        def find_trainer = Current.hub.experience_trainers.find(params[:id])

        def new_contact!
          email = params[:email].to_s.strip
          existing = email.present? && Current.hub.contacts.people.find_by("LOWER(contacts.email) = ?", email.downcase)
          existing || Current.hub.contacts.create!(kind: "person", first_name: params[:first_name], last_name: params[:last_name], email: email.presence)
        end

        def serialize(trainer)
          {
            id: trainer.id, contact_id: trainer.contact_id, name: trainer.name, email: trainer.email,
            asbl_member: trainer.asbl_member?, link: public_experience_url(trainer.token),
            invitation_sent_at: trainer.invitation_sent_at
          }
        end
      end
    end
  end
end
