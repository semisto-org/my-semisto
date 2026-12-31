module Api
  module V1
    # v2 : Semisto Experience dans l'Academy en React (`/app/academy/experience`,
    # `/app/academy/experience/:id` et les volets formateur·rices, convention et
    # répartition), dans le hub courant.
    #
    # La garde est celle des écrans v1 (`Academio::ExperienceSlotsController`,
    # grant `academio`) : le scope `academio` d'`Api::V1::Academio::BaseController`,
    # relu à chaque requête. Les dates se lisent par `Current.hub.experience_slots`
    # (une date d'un autre hub n'existe pas : 404). Les gestes passent par les
    # routes déjà là (`/academio/experience_slots`, `/academio/experience_proposals`).
    class MyAcademyExperienceController < Academio::BaseController
      # Le calendrier d'une année (`year`, sinon celle de la prochaine date ouverte).
      def index
        calendar = ::Academio::ExperienceCalendar.new(hub: Current.hub, annee: requested_year)
        render json: AcademyExperienceResource.new(calendar).serialize
      end

      # La page d'une date : ses propositions, son formulaire, sa suppression.
      def show
        slot = Current.hub.experience_slots.includes(:training_location, :project).find(params[:id])
        proposals = slot.experience_proposals.includes(:experience_agreement, experience_trainer: :contact).order(:created_at, :id).to_a
        calendar = ::Academio::ExperienceCalendar.new(hub: Current.hub, annee: slot.date.year)
        page = AcademyExperienceDateResource::Page.new(slot, proposals, calendar)
        render json: AcademyExperienceDateResource.new(page).serialize
      end

      # Les formateur·rices invité·es et leur lien, comme `/academio/experience/trainers`.
      def formateurs
        trainers = Current.hub.experience_trainers.includes(:contact, :experience_proposals).sort_by { |t| t.name.to_s.downcase }
        candidates = Contact.animateurs_proposables(Current.hub).where.not(id: trainers.map(&:contact_id))
        links = trainers.to_h { |t| [ t.id, public_experience_url(t.token) ] }
        page = AcademyExperienceSettingsResource::Trainers.new(trainers, candidates.to_a, links, public_experience_call_url(Current.hub.slug))
        render json: AcademyExperienceSettingsResource::TrainersResource.new(page).serialize
      end

      # La convention en vigueur et ses versions, comme `/academio/experience/convention`.
      def convention
        versions = Current.hub.experience_agreements.order(version: :desc).includes(:published_by).to_a
        page = AcademyExperienceSettingsResource::AgreementDocument.new(versions.first, versions)
        render json: AcademyExperienceSettingsResource::AgreementResource.new(page).serialize
      end

      # La répartition en vigueur, le formulaire et l'historique, comme `/academio/experience/share-rules`.
      def repartition
        rules = Current.hub.experience_share_rules.chronological.includes(:pot_project).to_a
        projects = Current.hub.projects.where(status: "active").where.not(kind: "academy").order(:name).to_a
        in_force = ExperienceShareRule.in_force_on(Current.hub, Date.current)
        page = AcademyExperienceSettingsResource::Breakdown.new(in_force, rules, projects)
        render json: AcademyExperienceSettingsResource::BreakdownResource.new(page).serialize
      end

      # Les fils relais, le plus récent d'abord, comme `/academio/experience/messages`.
      def messages
        last = Current.hub.experience_messages.group(:experience_relay_id).order(Arel.sql("MAX(experience_messages.id) DESC"))
                          .limit(200).pluck(:experience_relay_id, Arel.sql("MAX(experience_messages.id)"), Arel.sql("COUNT(*)"))
        relay = Current.hub.experience_relays.includes(:project, participant: :contact).where(id: last.map(&:first)).index_by(&:id)
        messages = ExperienceMessage.where(id: last.map(&:second)).index_by(&:id)
        rows = last.filter_map do |relay_id, last_id, number|
          { relais: relay[relay_id], dernier: messages[last_id], nombre: number } if relay[relay_id]
        end
        render json: AcademyExperienceMessagesResource::ThreadsResource.new(AcademyExperienceMessagesResource::ThreadsView.new(rows)).serialize
      end

      # Un fil, comme `/academio/experience/messages/:id`.
      def fil
        relay = find_relay
        page = AcademyExperienceMessagesResource::ThreadView.new(relay, relay.experience_messages.chronological.includes(:author).last(200))
        render json: AcademyExperienceMessagesResource::ThreadResource.new(page).serialize
      end

      # Répondre à l'inscrit à la place du formateur, comme
      # `Academio::ExperienceConversationsController#reply` : le formateur en
      # reçoit une copie cachée.
      def answer
        relay = find_relay
        return render_error("participant_without_email", :unprocessable_content) if relay.participant_email.blank?
        return render_error("relay_closed", :unprocessable_content) unless relay.open?

        message = relay.experience_messages.create!(hub: relay.hub, direction: "to_participant", author: Current.user,
                                                     subject: params[:subject], body: params[:body].to_s.strip)
        ExperienceMailer.relay(message).deliver_later
        render json: { experience_message: { id: message.id }, annonce: I18n.t("my_semisto.experience.messages.sent", name: relay.participant_name) },
               status: :created
      end

      private

      def find_relay = Current.hub.experience_relays.includes(:project, participant: :contact).find(params[:id])


      def requested_year
        params[:year].to_s.match?(/\A\d{4}\z/) ? params[:year].to_i : nil
      end
    end
  end
end
