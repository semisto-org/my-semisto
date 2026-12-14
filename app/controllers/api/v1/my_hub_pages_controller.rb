module Api
  module V1
    # v2 (#376): the hub page, `GET /my/hubs/:id/page` (`HubPage`). Any hub of
    # the bearer's team memberships, not only the session's: the sidebar lists
    # them all. A hub the bearer is not a member of is a 404, never its content.
    # The token must carry `projecto` for THAT hub. Team sessions only: the
    # member-portal session keeps its own home. Read only.
    class MyHubPagesController < BaseController
      def show
        membership = Current.user.memberships.includes(:hub).find_by(hub_id: params[:id])
        return render_not_found unless membership

        hub = membership.hub
        return render_error("insufficient_scope", :forbidden, required: "projecto") unless @current_api_token.scope?(:projecto, hub)

        Current.hub = hub
        render json: { hub_page: HubPage.new(Current.user, hub, impersonation: impersonating?).as_json }
      end
    end
  end
end
