module Api
  module V1
    # v2 : le Hill Chart d'un projet (`CollineDuProjet`), par la même porte que
    # l'onglet Tâches (projet pris dans un de mes hubs, puis `Project.openable_by`).
    #   · GET    …/hill_chart                     : la colline, ses listes, son historique ;
    #   · POST   …/hill_chart/updates             : « Enregistrer cette mise à jour »
    #            (positions glissées, note, « qui est prévenu ») ;
    #   · POST   …/hill_chart/lists/:id/tracking  : suivre une liste sur la colline ;
    #   · DELETE …/hill_chart/lists/:id/tracking  : ne plus la suivre.
    # Les écritures disent 403 `read_only_project` à un lecteur, et sont refusées
    # pendant une prise d'identité (elles parlent au nom de la personne).
    class MyProjectHillChartsController < BaseController
      before_action :resoudre_le_projet
      before_action :refuser_en_lecture_seule, except: :show
      before_action :refuser_prise_d_identite, except: :show

      def show
        render json: { hill_chart: colline.as_json }
      end

      def create
        liste_ids = colline.listes.map { |l| l.id.to_s }
        positions = positions_params.slice(*liste_ids)
        HillChartSnapshot.record!(colline.todoset, actor: Current.user, dragged: positions, note: params[:note],
                                                   notify: params[:notify], notify_user_ids: notify_user_ids)
        render json: { hill_chart: colline_neuve.as_json }, status: :created
      end

      def track
        liste = colline.liste!(params[:id])
        liste.recordable.track_on_hill!(colline.todoset)
        render json: { hill_chart: colline_neuve.as_json }
      end

      def untrack
        liste = colline.liste!(params[:id])
        liste.recordable.untrack_on_hill!
        render json: { hill_chart: colline_neuve.as_json }
      end

      private

      def resoudre_le_projet
        @projet = TachesDuProjet.trouver(Current.user, params[:project_id]) or return render_not_found
        Current.hub = @projet.hub
        require_scope!(:projecto)
        return if performed?

        render_not_found unless colline.todoset
      rescue ActiveRecord::RecordNotFound
        render_not_found
      end

      def refuser_en_lecture_seule
        render_read_only_project if !performed? && @projet.read_only_for?(Current.user)
      end

      def refuser_prise_d_identite
        return if performed? || Current.impersonation.nil?

        render_error("impersonation_refused", :forbidden, message: I18n.t("missions.impersonation_refused"))
      end

      def colline = (@colline ||= CollineDuProjet.new(Current.user, @projet))
      def colline_neuve = (@colline = CollineDuProjet.new(Current.user, @projet))

      # { "<liste_id>" => 0..100 }, que les listes de CE projet (le reste est écarté).
      def positions_params
        raw = params[:positions]
        return {} if raw.blank?

        (raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h : raw.to_h).transform_keys(&:to_s)
      end

      # Seules des personnes que le projet peut désigner reçoivent la notification.
      def notify_user_ids
        Array(params[:notify_user_ids]).map(&:to_i) & @projet.assignable_users.pluck(:id)
      end
    end
  end
end
