module Api
  module V1
    # « Projets de design » in the Messagerie: the discussions of the hub's maps
    # in Semisto Terranova (`Messagerie::MapRooms`), to read. Terranova says
    # what the caller may read; an impersonated session reads none of it.
    class MyMessagingMapsController < BaseController
      before_action -> { require_scope!(:projecto) }
      before_action :refuse_impersonation!

      ANSWERS = { "not_found" => :not_found, "unknown_member" => :forbidden, "several_members" => :forbidden }.freeze

      rescue_from(Terranova::Error) do |error|
        status = ANSWERS[error.code]
        status ? render_error(error.code, status) : render_error("terranova_unreachable", :service_unavailable)
      end

      # Always a 200: the rest of the Messagerie does not wait for Terranova.
      def index = render(json: { map_rooms: map_rooms.list })

      def messages
        before = params[:before].to_s[/\A\d{1,18}\z/]
        render json: map_rooms.messages(params[:id], before: before)
      end

      def read
        map_rooms.read!(params[:id])
        head :no_content
      end

      def file = render(json: { url: map_rooms.file(params[:id], params[:message_id], params[:kind]) })

      private

      def map_rooms = Messagerie::MapRooms.new(hub: current_hub, user: Current.user)

      def refuse_impersonation!
        render_error("impersonation_refused", :forbidden) if !performed? && impersonating?
      end
    end
  end
end
