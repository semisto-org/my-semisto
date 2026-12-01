module Tenancy
  extend ActiveSupport::Concern

  included do
    before_action :set_current_hub
    helper_method :current_hub, :current_membership
  end

  private
    # Resolve the active hub from the session (validated against the user's
    # memberships), falling back to the user's first membership. Hub isolation
    # is enforced everywhere by scoping queries through Current.hub.
    def set_current_hub
      return unless Current.user
      Current.hub = current_membership&.hub
      session[:hub_id] = Current.hub&.id
    end

    def current_membership
      return @current_membership if defined?(@current_membership)
      memberships = Current.user.memberships
      @current_membership =
        (session[:hub_id] && memberships.find_by(hub_id: session[:hub_id])) ||
        memberships.order(:created_at, :id).first
    end

    def current_hub
      Current.hub
    end

    def require_hub
      redirect_to hubs_path, alert: t("flash.tenancy.choose_hub") unless current_hub
    end

    def require_admin
      redirect_to root_path, alert: t("flash.tenancy.admins_only") unless current_membership&.admin?
    end

    # ISC-202 — garde d'accès par interface de la constellation. Un User sans
    # grant pour l'interface demandée est refusé. Réutilisé par les shells
    # d'interface (issue #128) ; Projecto n'appelle jamais cette garde (ISC-203).
    def require_interface_grant!(interface)
      return if Current.user&.granted?(interface)
      redirect_to root_path, alert: t("flash.tenancy.interface_denied")
    end
end
