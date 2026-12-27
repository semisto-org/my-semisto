module Api
  module V1
    module HubSettings
      # The key to the hub's team in Semisto Terranova. A gesture of the screen:
      # it opens every map discussion of the team to the hub's members.
      class TerranovaLinksController < BaseController
        before_action :require_screen!
        before_action :refuse_impersonation!

        # Tried on Terranova first, and never given back.
        def create
          return render_error("key_required", :unprocessable_content) if params[:key].blank?

          TerranovaLink.connect!(hub: current_hub, key: params[:key], by: Current.user)
          render json: { hub_terranova: HubTerranova.new(hub: current_hub.reload).as_json }
        rescue Terranova::Error => e
          render_error(e.code == "invalid_key" ? "invalid_key" : "terranova_unreachable", :unprocessable_content)
        end

        def destroy
          current_hub.terranova_link&.destroy!
          head :no_content
        end

        private

        def refuse_impersonation!
          render_error("impersonation_refused", :forbidden) if !performed? && impersonating?
        end
      end
    end
  end
end
