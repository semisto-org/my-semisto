module Api
  module V1
    # « Projets de design » in the Messagerie: the discussions of the hub's maps
    # in Semisto Terranova (`MessagingHub::MapRooms`), and the ones with their
    # clients, under `/client`. Terranova says what the
    # caller may read and write; an impersonated session does neither.
    class MyMessagingMapsController < BaseController
      before_action -> { require_scope!(:projecto) }
      before_action :refuse_impersonation!

      ANSWERS = {
        "not_found" => :not_found, "unknown_member" => :forbidden, "several_members" => :forbidden, "closed" => :forbidden, "not_yours" => :forbidden,
        "cannot_join" => :forbidden, "being_sent" => :conflict, "thread_gone" => :unprocessable_content, "no_guest" => :unprocessable_content, "too_large" => :unprocessable_content,
        "invalid" => :unprocessable_content, "too_many" => :too_many_requests
      }.freeze
      # What Terranova takes with a message: `Api::Hub::MessagesController::FILE_MAX` over there.
      FILE_MAX = 50.megabytes

      rescue_from(ApiDirectUpload::Refused) { |error| render_error(error.code, :unprocessable_content) }
      rescue_from(Terranova::Error) do |error|
        status = ANSWERS[error.code]
        status ? render_error(error.code, status, **{ message: error.reason }.compact) : render_error("terranova_unreachable", :service_unavailable)
      end

      # Always a 200: the rest of the Messagerie does not wait for Terranova.
      def index = render(json: { map_rooms: map_rooms.list })

      def messages
        before = params[:before].to_s[/\A\d{1,18}\z/]
        render json: map_rooms.messages(params[:id], before: before)
      end

      # Files sent first through `/direct_uploads`; Terranova keeps them, not us.
      def write
        message = { body: params[:body].to_s, parent_id: params[:parent_id].presence, key: params[:key].presence, file: blob(:file), voice: blob(:voice) }
        render json: { message: map_rooms.write(params[:id], message) }, status: :created
      end

      def edit = render(json: { message: map_rooms.edit(params[:id], params[:message_id], params[:body].to_s) })

      def destroy
        map_rooms.delete(params[:id], params[:message_id])
        head :no_content
      end

      def applaud = render(json: { message: map_rooms.applaud(params[:id], params[:message_id], request.post?) })

      def read
        map_rooms.read!(params[:id])
        head :no_content
      end

      def level
        map_rooms.level!(params[:id], params[:level].to_s)
        head :no_content
      end

      def file = render(json: { url: map_rooms.file(params[:id], params[:message_id], params[:kind]) })

      private

      def blob(name)
        return if params[name].blank?

        ApiDirectUpload.blob_for!(params[name], user: Current.user, hub: current_hub).tap do |blob|
          raise Terranova::Error.new("too_large") if blob.byte_size > FILE_MAX
        end
      end

      # From the route alone: a parameter never sends to a client what was meant for the team.
      def map_rooms = MessagingHub::MapRooms.new(hub: current_hub, user: Current.user, side: request.path_parameters[:side] || "team")

      def refuse_impersonation!
        render_error("impersonation_refused", :forbidden) if !performed? && impersonating?
      end
    end
  end
end
