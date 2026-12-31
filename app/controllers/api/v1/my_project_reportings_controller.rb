module Api
  module V1
    # v2 : l'onglet « Reporting » d'un projet (`RapportDuProjet`), en lecture.
    # Les chiffres sont ceux de `ReportingController#show` (v1), calculés de la
    # même façon ; la saisie de temps se fait dans « Mes heures ».
    #
    # Le scope se juge d'abord, avant toute recherche (un jeton sans `projecto`
    # ne sonde rien), puis à nouveau dans le hub du PROJET. La porte est celle
    # de la v1, `Project.readable_in_hub` : un projet hors de mes hubs, à la
    # corbeille, un gabarit, une session Academy dont je ne suis pas, ou tout
    # projet qui n'est pas à moi quand mon adhésion dit « Ses projets » : 404.
    class MyProjectReportingsController < BaseController
      before_action -> { require_scope!(:projecto) }

      def show
        project = RapportDuProjet.trouver(Current.user, params[:project_id]) or return render_not_found
        Current.hub = project.hub
        require_scope!(:projecto)
        return if performed?

        render json: { project_reporting: RapportDuProjet.new(Current.user, project).as_json }
      end
    end
  end
end
