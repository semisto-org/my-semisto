module Api
  module V1
    module Academio
      # Les activités = les projets academy, vues par la lentille : type, lieu,
      # inscrits, prochaines séances.
      #
      # DEUX CHIFFRES, ET ILS NE DISENT PAS LA MÊME CHOSE (#1077) :
      #   • `registered_count` — les inscriptions vivantes (registered|confirmed) ;
      #   • `seats_taken` / `awaiting_deposit` — les places réellement PRISES (acompte
      #     reçu) et celles qui attendent leur acompte. C'est la définition du
      #     Remplissage et de l'en-tête de l'outil Formation : le CLI et les agents
      #     doivent lire le même nombre que l'écran, sinon ce sont deux mensonges.
      class ActivitiesController < BaseController
        def index
          activities = hub_academy_projects.includes(:training_type, :training_location).order(:name)
          ids = activities.map(&:id)
          registered = registered_counts(ids)
          seats = ::Academio::SeatCounts.by_activity(ids)
          render json: {
            activities: activities.map { |a| serialize(a, registered_count: registered[a.id] || 0, seats: seats[a.id]) }
          }
        end

        def show
          activity = hub_academy_projects.find(params[:id])
          sessions = visible_recordings.active
            .where(recordable_type: "ScheduleEntry", bucket_id: activity.id)
            .preload(:recordable).sort_by { |r| r.recordable.starts_at || Time.at(0) }
          render json: {
            activity: serialize(activity, registered_count: registered_counts([ activity.id ])[activity.id] || 0,
                                          seats: ::Academio::SeatCounts.for(activity)).merge(
              sessions: sessions.map { |r|
                e = r.recordable
                { recording_id: r.id, title: r.title, starts_at: e.starts_at, ends_at: e.ends_at,
                  all_day: e.all_day, location: e.location }
              },
              # #1017 — le bilan de l'activité, calculé par le MÊME rapport que
              # les deux écrans (lentille et sous-page « Bilan » de l'outil). Sans
              # lui, le CLI et les agents devaient rejouer le calcul à la main —
              # c'est-à-dire en inventer une quatrième version.
              finances: ::Academio::ActivityFinancialReport.for(activity).to_h
            )
          }
        end

        private

        def registered_counts(project_ids)
          Participant.joins(:recording)
            .where(recordings: { bucket_type: "Project", bucket_id: project_ids }, status: %w[registered confirmed])
            .group("recordings.bucket_id").count
        end

        def serialize(project, registered_count:, seats:)
          {
            id: project.id, name: project.name, status: project.status,
            # planned | published | confirmed | done | cancelled — une activité annulée n'attend rien.
            academy_status: project.academy_status,
            training_type: project.training_type&.name,
            training_location: project.training_location&.name,
            registered_count: registered_count,
            seats_taken: seats.taken,
            awaiting_deposit: seats.awaiting
          }
        end
      end
    end
  end
end
