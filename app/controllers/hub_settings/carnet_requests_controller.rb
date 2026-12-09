module HubSettings
  # 2026-10-23 — Carnets, phase 2 : les DEMANDES de sujets des membres, vues
  # par les admins du hub, les plus votées d'abord.
  #   index        → les demandes ouvertes, puis les résolues.
  #   fulfill      → réalisée : un carnet en ligne du hub y répond.
  #   close/reopen → la clore (sans suite), la rouvrir.
  #   destroy      → la supprimer avec ses votes.
  class CarnetRequestsController < BaseController
    before_action :set_request, only: %i[fulfill close reopen destroy]

    def index
      return redirige_vers_react
      @open_requests = current_hub.carnet_requests.unresolved.by_votes.includes(:member, :rich_text_description).to_a
      @resolved = current_hub.carnet_requests.resolved.order(resolved_at: :desc).includes(:member, :carnet).to_a
      @published_carnets = current_hub.carnets.published.order(:title).to_a
    end

    def fulfill
      carnet = current_hub.carnets.published.find_by(id: params[:carnet_id])
      return redirect_to(hub_settings_carnet_requests_path, alert: t("carnets.admin.requests.flash.choose_carnet")) unless carnet

      @carnet_request.fulfill!(carnet)
      redirect_to hub_settings_carnet_requests_path, notice: t("carnets.admin.requests.flash.fulfilled")
    end

    def close
      @carnet_request.close!
      redirect_to hub_settings_carnet_requests_path, notice: t("carnets.admin.requests.flash.closed")
    end

    def reopen
      @carnet_request.reopen!
      redirect_to hub_settings_carnet_requests_path, notice: t("carnets.admin.requests.flash.reopened")
    end

    def destroy
      @carnet_request.destroy!
      redirect_to hub_settings_carnet_requests_path, notice: t("carnets.admin.requests.flash.deleted")
    end

    private

    def set_request
      @carnet_request = current_hub.carnet_requests.find(params[:id])
    end
  end
end
