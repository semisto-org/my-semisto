module Api
  module V1
    # ISC-407 (solde) — le fil d'activité et le journal d'un recording, avec la
    # même règle d'accès que l'écran (Event.visible_to — jamais l'activité d'un
    # invite_only dont on n'est pas membre), et l'agrégat « la totale ».
    class ActivityController < BaseController
      def index
        scope = Event.visible_to(Current.user, Current.hub).order(created_at: :desc)
        scope = scope.where(bucket_id: params[:project_id]) if params[:project_id].present?
        events = scope.offset(params[:offset].to_i).limit(100).includes(:actor)
        render json: { events: events.map { |e| serialize(e) } }
      end

      def recording_events
        recording = visible_recordings.find(params[:recording_id])
        events = Event.where(target_type: "Recording", target_id: recording.id)
          .order(created_at: :desc).limit(200).includes(:actor)
        render json: { events: events.map { |e| serialize(e) } }
      end

      def everything
        base = visible_recordings.active
        render json: {
          counts: base.group(:recordable_type).count.sort_by { |_, n| -n }.to_h,
          recents: base.order(created_at: :desc).limit(20).map { |r|
            { id: r.id, type: r.recordable_type, title: r.title, project_id: r.bucket_id }
          }
        }
      end

      private

      def serialize(event)
        {
          id: event.id, action: event.action,
          actor: event.actor&.full_name, # #1063 (ISC-968 c)
          target_type: event.target_type, target_id: event.target_id,
          project_id: event.bucket_id, details: event.details,
          created_at: event.created_at
        }
      end
    end
  end
end
