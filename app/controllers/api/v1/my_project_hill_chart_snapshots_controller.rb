module Api
  module V1
    # v2 : la page de discussion d'un instantané du Hill Chart
    # (`hill_chart_snapshots#show` en v1), résolue dans le hub du projet
    # (`ProjectHubResolution`). Les commentaires, boosts et abonnements passent
    # par la spine (`/recordings/:id/...`), « lu » aussi (`/recordings/:id/read`) :
    # seule la lecture vit ici.
    class MyProjectHillChartSnapshotsController < BaseController
      include ProjectHubResolution

      before_action -> { require_scope!(:projecto) }

      def show
        in_project_hub do |project, _hub|
          page = InstantaneDeColline.new(Current.user, project, params[:id])
          note_visit(page.instantane)
          render json: { project_hill_chart_snapshot: page.as_json }
        end
      end

      private

      # Comme `hill_chart_snapshots#show` : ouvrir compte comme une visite, et
      # une trace de confort n'échoue jamais la lecture.
      def note_visit(recording)
        RecordingVisit.touch_visit(user: Current.user, recording: recording)
      rescue StandardError
        nil
      end
    end
  end
end
