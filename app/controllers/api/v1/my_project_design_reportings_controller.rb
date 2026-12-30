module Api
  module V1
    # v2 : le reporting d'un projet de design (`RapportDesignDuProjet`), ce que
    # l'onglet Reporting v1 rend dans `reporting/_design_finances`. Lecture :
    # les deux gestes de l'écran (montant du devis, « Projet interne ») passent
    # par `PATCH /api/v1/projects/{id}`.
    #
    # Le scope se juge d'abord, avant toute recherche, puis à nouveau dans le
    # hub du PROJET. La porte est celle de la v1, `readable_in_hub` ; un projet
    # qui n'est pas de design, hors de mes hubs, à la corbeille ou un gabarit :
    # 404.
    class MyProjectDesignReportingsController < BaseController
      before_action -> { require_scope!(:projecto) }

      def show
        project = RapportDesignDuProjet.trouver(Current.user, params[:project_id]) or return render_not_found
        Current.hub = project.hub
        require_scope!(:projecto)
        return if performed?

        # Comme l'écran v1 : l'offre acceptée vient de la carte du Designer, lue
        # en arrière-plan ; une lecture périmée en redemande une, jamais pendant
        # la réponse.
        project.tools.where(kind: "designer_map", enabled: true).each { _1.refresh_designer_card_later if _1.designer_card_stale? }
        render json: { project_design_reporting: RapportDesignDuProjet.new(Current.user, project).as_json }
      end
    end
  end
end
