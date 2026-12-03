module Api
  module V1
    module HubSettings
      # C8 — the members' marketplace settings through the API, mirror of
      # `::HubSettings::MarketplaceController`: the moderators (members of the
      # hub, `moderator_ids` replaces the list) and the monthly cap of rewards
      # per member. Same model methods (`MarketplaceModerator.assign!`,
      # `MarketplaceReward.set_monthly_cap!`), same guard (hub admins).
      #
      # One difference with v1, on purpose: the update is ATOMIC. v1 saved the
      # moderators and then refused a bad cap; here a refused cap leaves the
      # moderators as they were too.
      class MarketplaceController < BaseController
        def show = render(json: settings_json)

        def update
          refused = false
          ActiveRecord::Base.transaction do
            MarketplaceModerator.assign!(current_hub, params[:moderator_ids]) if params.key?(:moderator_ids)
            if params.key?(:monthly_reward_cap) && !MarketplaceReward.set_monthly_cap!(current_hub, params[:monthly_reward_cap])
              refused = true
              raise ActiveRecord::Rollback
            end
          end
          return render_error("invalid", :unprocessable_content, field: "monthly_reward_cap", messages: [ I18n.t("marketplace.settings.cap_invalid") ]) if refused

          render json: settings_json
        end

        private

        def settings_json
          current_hub.reload
          { marketplace: {
            moderators: MarketplaceModerator.members_for(current_hub).map { { id: _1.id, name: _1.display_name } },
            monthly_reward_cap: MarketplaceReward.monthly_cap(current_hub),
            pending_rewards: current_hub.marketplace_rewards.pending.count
          } }
        end
      end
    end
  end
end
