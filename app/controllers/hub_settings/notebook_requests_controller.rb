module HubSettings
  # 2026-10-23 — Carnets, phase 2 : les DEMANDES de sujets des membres, vues
  # par les admins du hub, les plus votées d'abord.
  #   index        → les demandes ouvertes, puis les résolues.
  #   fulfill      → réalisée : un carnet en ligne du hub y répond.
  #   close/reopen → la clore (sans suite), la rouvrir.
  #   destroy      → la supprimer avec ses votes.
  class NotebookRequestsController < BaseController
    before_action :set_request, only: %i[fulfill close reopen destroy]

    def index
      redirects_to_react
    end

    def fulfill
      notebook = current_hub.notebooks.published.find_by(id: params[:notebook_id])
      return redirect_to(hub_settings_notebook_requests_path, alert: t("carnets.admin.requests.flash.choose_carnet")) unless notebook

      @notebook_request.fulfill!(notebook)
      redirect_to hub_settings_notebook_requests_path, notice: t("carnets.admin.requests.flash.fulfilled")
    end

    def close
      @notebook_request.close!
      redirect_to hub_settings_notebook_requests_path, notice: t("carnets.admin.requests.flash.closed")
    end

    def reopen
      @notebook_request.reopen!
      redirect_to hub_settings_notebook_requests_path, notice: t("carnets.admin.requests.flash.reopened")
    end

    def destroy
      @notebook_request.destroy!
      redirect_to hub_settings_notebook_requests_path, notice: t("carnets.admin.requests.flash.deleted")
    end

    private

    def set_request
      @notebook_request = current_hub.notebook_requests.find(params[:id])
    end
  end
end
