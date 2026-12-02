module Api
  module V1
    # v2 : Semisto Experience dans l'Academy en React (`/app/academy/experience`
    # et `/app/academy/experience/:id`), dans le hub courant.
    #
    # La garde est celle des écrans v1 (`Academio::ExperienceSlotsController`,
    # grant `academio`) : le scope `academio` d'`Api::V1::Academio::BaseController`,
    # relu à chaque requête. Les dates se lisent par `Current.hub.experience_slots`
    # (une date d'un autre hub n'existe pas : 404). Les gestes passent par les
    # routes déjà là (`/academio/experience_slots`, `/academio/experience_proposals`).
    class MyAcademyExperienceController < Academio::BaseController
      # Le calendrier d'une année (`year`, sinon celle de la prochaine date ouverte).
      def index
        calendrier = ::Academio::ExperienceCalendrier.new(hub: Current.hub, annee: annee_demandee)
        render json: AcademyExperienceResource.new(calendrier).serialize
      end

      # La page d'une date : ses propositions, son formulaire, sa suppression.
      def show
        slot = Current.hub.experience_slots.includes(:training_location, :project).find(params[:id])
        propositions = slot.experience_proposals.includes(:experience_agreement, experience_trainer: :contact).order(:created_at, :id).to_a
        calendrier = ::Academio::ExperienceCalendrier.new(hub: Current.hub, annee: slot.date.year)
        page = AcademyExperienceDateResource::Page.new(slot, propositions, calendrier)
        render json: AcademyExperienceDateResource.new(page).serialize
      end

      private

      def annee_demandee
        params[:year].to_s.match?(/\A\d{4}\z/) ? params[:year].to_i : nil
      end
    end
  end
end
