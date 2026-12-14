module MySemisto
  # 2026-11-04 — LA QUÊTE DU WELCOME DAY, côté admins (Food Forest Heroes,
  # étape 3) : la liste des membres du hub et leurs trois pas, et le geste
  # « A rencontré l'équipe », pensé pour le téléphone, le jour même.
  class WelcomeQuestController < BaseController
    before_action :require_asbl_member!
    before_action :refuse_impersonation, only: :met
    before_action :set_admin_hubs

    def index
      return if redirige_vers_react

      @q = params[:q].to_s.strip.first(80)
      members = Member.where(id: MemberEnrollment.associatives.where(hub_id: @admin_hub_ids).select(:member_id))
      members = members.where("unaccent(lower(members.name)) LIKE unaccent(lower(?))", "%#{Member.sanitize_sql_like(@q)}%") if @q.present?
      @rows = members.includes(:member_badges, :mission_interests).order(:name).limit(300).map { [ _1, WelcomeQuest.new(_1) ] }
      # Ceux qui ont commencé sans avoir fini d'abord : c'est eux qu'on cherche.
      @rows.sort_by! { |m, q| [ q.complete? ? 2 : (q.started? ? 0 : 1), m.name.to_s ] }
    end

    def met
      member = Member.where(id: MemberEnrollment.associatives.where(hub_id: @admin_hub_ids).select(:member_id)).find_by(id: params[:member_id])
      return head(:not_found) unless member
      member.update!(welcome_met_at: Time.current, welcome_met_by: current_member) unless member.welcome_met_at
      badge = WelcomeQuest.new(member).award_if_complete!(by: current_member)
      notice = badge ? t("missions.quest.admin.met_badge", name: member.display_name) : t("missions.quest.admin.met", name: member.display_name)
      redirect_to my_semisto_path("/missions/welcome#{"?q=#{CGI.escape(params[:q])}" if params[:q].present?}"), notice: notice
    end

    private

    def set_admin_hubs
      @admin_hub_ids = CarnetTeamMember.admin_hub_ids(current_member) & Mission.hub_ids_for(current_member)
      head(:not_found) if @admin_hub_ids.empty?
    end

    def refuse_impersonation
      redirect_to my_semisto_path("/missions"), alert: t("missions.impersonation_refused") if impersonating?
    end
  end
end
