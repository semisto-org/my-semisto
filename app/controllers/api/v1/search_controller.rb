module Api
  module V1
    # ISC-407 — la recherche globale, par l'API. Même index unique que l'écran
    # (`Recording.search`, insensible aux accents), même portée (visible_to) :
    # l'API ne trouve jamais plus que l'écran pour le même utilisateur.
    class SearchController < BaseController
      LIMIT = 50

      def index
        q = params[:q].to_s.strip
        return render_error("q_required", :unprocessable_content) if q.blank?

        scope = visible_recordings.active.search(q)
        scope = scope.where(recordable_type: params[:type]) if params[:type].present?
        scope = scope.where(bucket_id: params[:project_id]) if params[:project_id].present?
        recordings = scope.order(updated_at: :desc).offset(params[:offset].to_i).limit(LIMIT)

        projects = accessible_projects.where("projects.name ILIKE :l", l: "%#{ActiveRecord::Base.sanitize_sql_like(q)}%").limit(10)

        render json: {
          query: q,
          recordings: JSON.parse(RecordingResource.new(recordings).serialize)["recordings"],
          projects: projects.map { |p| { id: p.id, name: p.name, kind: p.kind } }
        }
      end
    end
  end
end
