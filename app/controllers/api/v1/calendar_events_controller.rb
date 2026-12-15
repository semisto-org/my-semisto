module Api
  module V1
    # Parité interface ↔ API — LE COMPOSER DU CALENDRIER DU HUB (`/calendar/new`).
    #
    # Jumeau de `CalendarController#create_event`. Ce que `POST /recordings`
    # (type ScheduleEntry) ne fait pas, et que l'écran fait :
    #   · la cible `"hub"` pose l'événement au calendrier du QG (ISC-59,
    #     `Hub#ensure_hq!`) ;
    #   · le calendrier du projet est INSTALLÉ s'il manque (`Project#schedule_root!`) ;
    #   · la composition entière (récurrence, participants, organisateurs, type
    #     de réunion, logistique, notifications) passe par le MÊME concern que
    #     l'écran, `ScheduleEntryComposition`.
    # La cible est cherchée parmi les projets où l'on ÉCRIT, actifs et hors
    # gabarit (`Project.calendar_targets_for`, la liste du composer) ; une autre
    # cible est refusée en le nommant (422 `no_project`), comme l'écran.
    #
    # Corps : `target_project_id` (ou `"hub"`) et `event: { title, starts_at,
    # ends_at, all_day, location, notes, recurrence, participant_ids: [], … }`.
    class CalendarEventsController < BaseController
      include ScheduleEntryComposition

      before_action { require_scope!(:projecto) }

      def create
        project = resolve_target_project
        return render_error("no_project", :unprocessable_content) unless project

        recording = create_schedule_entry!(project.schedule_root!(creator: Current.user))
        render json: RecordingResource.new(recording.reload).serialize, status: :created
      end

      private

      # Calendrier unique (2026-12-15) : sans cible, ou `"hub"`, l'événement va à
      # l'Agenda du hub. Une cible encore envoyée (ancien client, API) est lue
      # dans la même liste qu'avant, puis ramenée au calendrier unique par
      # `create_schedule_entry!` : seule une session Academy garde ses séances.
      def resolve_target_project
        id = params[:target_project_id].presence || params[:project_id]
        return Current.hub.ensure_hq!(Current.user) if id.blank? || id.to_s == "hub"

        Project.calendar_targets_for(Current.user, Current.hub).find_by(id: id)
      end

      # Le composant date + heure de l'écran (#252) — le concern l'appelle. Même
      # règle qu'`ApplicationController#combine_date_time!` : `starts_at_date` +
      # `starts_at_time` deviennent `starts_at`. Un client qui envoie directement
      # `starts_at` n'est pas touché.
      def combine_date_time!(scoped, *attrs)
        return unless scoped.respond_to?(:delete)

        attrs.each do |attr|
          date = scoped.delete("#{attr}_date")
          time = scoped.delete("#{attr}_time")
          next if date.blank?

          scoped[attr] = "#{date}T#{time.presence || "00:00"}"
        end
      end
    end
  end
end
