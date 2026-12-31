module Api
  module V1
    # v2 : le Hill Chart d'un projet (`ProjectHill`), par la même porte que
    # l'onglet Tâches (projet pris dans un de mes hubs, puis `Project.openable_by`).
    #   · GET    …/hill_chart                     : la colline, ses listes, son historique ;
    #   · POST   …/hill_chart/updates             : « Enregistrer cette mise à jour »
    #            (positions glissées, note, « qui est prévenu ») ;
    #   · POST   …/hill_chart/lists/:id/tracking  : suivre une liste sur la colline ;
    #   · DELETE …/hill_chart/lists/:id/tracking  : ne plus la suivre.
    # Les écritures disent 403 `read_only_project` à un lecteur, et sont refusées
    # pendant une prise d'identité (elles parlent au nom de la personne).
    class MyProjectHillChartsController < BaseController
      before_action :resolve_project
      before_action :refuse_when_read_only, except: :show
      before_action :refuse_impersonating, except: :show

      def show
        render json: { hill_chart: hill.as_json }
      end

      def create
        list_ids = hill.lists.map { |l| l.id.to_s }
        positions = positions_params.slice(*list_ids)
        HillChartSnapshot.record!(hill.todoset, actor: Current.user, dragged: positions, note: params[:note],
                                                   notify: params[:notify], notify_user_ids: notify_user_ids)
        render json: { hill_chart: new_hill.as_json }, status: :created
      end

      def track
        list = hill.list!(params[:id])
        list.recordable.track_on_hill!(hill.todoset)
        render json: { hill_chart: new_hill.as_json }
      end

      def untrack
        list = hill.list!(params[:id])
        list.recordable.untrack_on_hill!
        render json: { hill_chart: new_hill.as_json }
      end

      private

      def resolve_project
        @project = ProjectTasks.find(Current.user, params[:project_id]) or return render_not_found
        Current.hub = @project.hub
        require_scope!(:projecto)
        return if performed?

        render_not_found unless hill.todoset
      rescue ActiveRecord::RecordNotFound
        render_not_found
      end

      def refuse_when_read_only
        render_read_only_project if !performed? && @project.read_only_for?(Current.user)
      end

      def refuse_impersonating
        return if performed? || Current.impersonation.nil?

        render_error("impersonation_refused", :forbidden, message: I18n.t("missions.impersonation_refused"))
      end

      def hill = (@hill ||= ProjectHill.new(Current.user, @project))
      def new_hill = (@hill = ProjectHill.new(Current.user, @project))

      # { "<list_id>" => 0..100 }, que les listes de CE projet (le reste est écarté).
      def positions_params
        raw = params[:positions]
        return {} if raw.blank?

        (raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h : raw.to_h).transform_keys(&:to_s)
      end

      # Seules des personnes que le projet peut désigner reçoivent la notification.
      def notify_user_ids
        Array(params[:notify_user_ids]).map(&:to_i) & @project.assignable_users.pluck(:id)
      end
    end
  end
end
