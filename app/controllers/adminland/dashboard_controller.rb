module Adminland
  class DashboardController < BaseController
    def index
      @members_count = current_hub.memberships.count
      @projects_count = current_hub.projects.count
      # 1132 — section « Administrateurs » dédiée (parité Basecamp).
      @admins = current_hub.memberships.where(role: "admin").includes(:user).map(&:user).sort_by(&:display_name)
    end
  end
end
