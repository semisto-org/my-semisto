module MySemisto
  # 2026-11-04 — FOOD FOREST HEROES, étape 5 : les membres proposent des
  # missions (idée de Michael).
  #   new / create  → un membre propose une idée (titre, description, chantier,
  #                   durée) ; les admins du hub sont prévenus par e-mail ;
  #   vote / unvote → les membres la soutiennent d'un « +1 » ;
  #   accept        → un admin la valide : elle devient à pourvoir, il la
  #                   complète ensuite (photos, temps prévu, référent) ;
  #   decline       → un admin la classe avec un mot pour la personne.
  class MissionProposalsController < BaseController
    before_action :require_asbl_member!
    before_action :refuse_impersonation
    before_action :set_hub_ids
    before_action :set_mission, only: %i[vote unvote accept decline]
    before_action :require_admin!, only: %i[accept decline]

    def new
      return if redirects_to_react

      @mission = Mission.new(hub_id: @hub_ids.first)
    end

    def create
      @mission = Mission.new(proposal_params.merge(hub_id: chosen_hub_id, created_by: current_member, status: "proposed", proposed_at: Time.current))
      if @mission.save
        MissionMailer.proposal(@mission).deliver_later
        redirect_to my_semisto_path("/missions/#{@mission.id}"), notice: t("missions.proposals.created")
      else
        render :new, status: :unprocessable_entity
      end
    end

    def vote
      return redirect_to(mission_path) unless @mission.proposed?
      vote = @mission.votes.find_or_initialize_by(member: current_member)
      vote.save ? redirect_to(back_path, notice: t("missions.proposals.voted")) : redirect_to(back_path, alert: vote.errors.full_messages.to_sentence)
    end

    def unvote
      @mission.votes.where(member: current_member).destroy_all
      redirect_to back_path, notice: t("missions.proposals.unvoted")
    end

    def accept
      return redirect_to(mission_path) unless @mission.proposed?
      @mission.update!(status: "open", decision_note: params[:note].to_s.strip.first(2000).presence)
      MissionMailer.proposal_accepted(@mission).deliver_later
      redirect_to my_semisto_path("/missions/#{@mission.id}/edit"), notice: t("missions.proposals.accepted")
    end

    def decline
      return redirect_to(mission_path) unless @mission.proposed?
      @mission.update!(status: "archived", decision_note: params[:note].to_s.strip.first(2000).presence)
      MissionMailer.proposal_declined(@mission).deliver_later
      redirect_to my_semisto_path("/missions"), notice: t("missions.proposals.declined")
    end

    private

    def set_hub_ids
      @hub_ids = Mission.hub_ids_for(current_member)
      @admin_hub_ids = NotebookTeamMember.admin_hub_ids(current_member) & @hub_ids
      head(:not_found) if @hub_ids.empty?
    end

    def set_mission
      @mission = Mission.where(hub_id: @hub_ids).find_by(id: params[:id])
      head(:not_found) unless @mission && (@mission.member_visible? || @admin_hub_ids.include?(@mission.hub_id))
    end

    def require_admin!
      head(:not_found) unless @admin_hub_ids.include?(@mission.hub_id)
    end

    def chosen_hub_id
      wanted = params.dig(:mission, :hub_id).to_i
      @hub_ids.include?(wanted) ? wanted : @hub_ids.first
    end

    def proposal_params
      params.fetch(:mission, {}).permit(*Mission::PROPOSAL_ATTRIBUTES)
    end

    def mission_path = my_semisto_path("/missions/#{@mission.id}")
    def back_path = params[:from] == "list" ? my_semisto_path("/missions#idees") : mission_path

    def refuse_impersonation
      redirect_to my_semisto_path("/missions"), alert: t("missions.impersonation_refused") if impersonating?
    end
  end
end
