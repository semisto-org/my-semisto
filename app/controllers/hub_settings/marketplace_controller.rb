module HubSettings
  # 2026-10-28 — la marketplace des membres : les admins désignent les
  # modérateurs parmi les membres du hub et fixent le plafond mensuel des
  # récompenses (0,1 Semos par annonce validée, 5 par mois par défaut).
  class MarketplaceController < BaseController
    def show
      return redirige_vers_react
      @candidates = Carnet.author_candidates(current_hub)
      @moderators = MarketplaceModerator.members_for(current_hub).to_a
      @cap = MarketplaceReward.monthly_cap(current_hub)
      @pending_rewards = current_hub.marketplace_rewards.pending.count
    end

    def update
      MarketplaceModerator.assign!(current_hub, params[:moderator_ids]) if params.key?(:moderator_ids)
      if params.key?(:monthly_reward_cap) && !MarketplaceReward.set_monthly_cap!(current_hub, params[:monthly_reward_cap])
        return redirect_to(hub_settings_marketplace_path, alert: t("marketplace.settings.cap_invalid"))
      end
      redirect_to hub_settings_marketplace_path, notice: t("marketplace.settings.saved")
    end
  end
end
