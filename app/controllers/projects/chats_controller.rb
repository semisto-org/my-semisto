module Projects
  # LE CHAT DU PROJET (Michael, 2026-10-05) — le bouton « Chat » de la barre du
  # projet remplace les tuiles Chat du dock. Deux gestes, et ce contrôleur ne
  # porte qu'eux :
  #
  #   update  — activer / désactiver le chat du projet (tous ses salons) ;
  #   salons  — ajouter un salon.
  #
  # Qui peut : tout membre du projet, comme pour la bascule d'un outil
  # (`ToolsController#update`) — décision Michael du 2026-10-05, « tous les
  # membres ». Un admin du hub aussi, pour la même raison qu'ailleurs.
  # L'ouverture d'un salon, elle, n'est pas ici : elle se fait dans la
  # Messagerie (`MessagingHub::Links.salon`).
  class ChatsController < ApplicationController
    before_action :require_hub
    before_action :set_project
    # C0 : switching the chat on or off is a project setting; adding a room
    # stays a member's gesture (Michael, 2026-10-05).
    before_action -> { head :forbidden unless @project.manageable_by?(Current.user) }, only: :update

    def update
      if ActiveModel::Type::Boolean.new.cast(params[:enabled])
        @project.enable_chat!(creator: Current.user)
        redirect_to @project, notice: t("flash.chats.enabled")
      else
        @project.disable_chat!
        redirect_to @project, notice: t("flash.chats.disabled")
      end
    end

    def salons
      name = params[:name].to_s.strip
      return redirect_to(@project, alert: t("flash.chats.name_required")) if name.blank?

      # Un salon ajouté à un chat désactivé le rallume : on ne crée pas une
      # pièce pour la laisser dans le noir.
      @project.enable_chat!(creator: Current.user) unless @project.chat_enabled?
      tool = @project.install_tool!(kind: "campfire", name: name, creator: Current.user)
      redirect_to MessagingHub::Links.salon(tool.root_recording), notice: t("flash.chats.salon_created")
    end

    private

    def set_project
      @project = current_hub.projects.find(params[:project_id])
      return head :not_found if @project.trashed?
      # Le hub qui a éteint le Chat n'a pas de chat à rallumer ici.
      return head :forbidden unless Tool.hub_offers?("campfire", current_hub)

      head :forbidden unless @project.members.include?(Current.user) || current_membership&.admin?
    end
  end
end
