module MySemisto
  # 2026-11-04 — FOOD FOREST HEROES, étape 2 : l'équipe d'une mission.
  #   assign / unassign   → un admin du hub confie la mission à un membre (il
  #                         reçoit un email) ou retire un appel pas encore accepté ;
  #   engagement / accept → le membre lit la note d'organisation (loi du
  #                         3 juillet 2005) et accepte : il devient Hero ;
  #   link_project        → un admin relie un projet du hub, ou le crée en un
  #                         clic : les Heroes y sont ajoutés pour pointer ;
  #   clear_flag          → le référent (ou un admin) dit ok à des heures
  #                         au-delà du temps prévu ;
  #   envelope            → le référent agrandit le temps prévu (un admin le
  #                         règle librement, depuis le formulaire aussi).
  class MissionTeamController < BaseController
    before_action :require_asbl_member!
    before_action :refuse_impersonation, except: :engagement
    before_action :set_mission
    before_action :require_admin!, only: %i[assign unassign link_project]

    def assign
      member = Member.find_by(id: params[:member_id])
      return redirect_to(mission_path, alert: t("missions.team.pick_someone")) unless member
      assignment = team.assign(member)
      if assignment.persisted?
        redirect_to mission_path(anchor: "equipe"), notice: t("missions.team.assigned", name: member.display_name)
      else
        redirect_to mission_path(anchor: "equipe"), alert: assignment.errors.full_messages.to_sentence
      end
    end

    # Un appel pas encore accepté se retire sans laisser de trace ; le départ
    # d'un Hero (raison, relais) vient à l'étape 4.
    def unassign
      assignment = team.unassign(params[:assignment_id])
      return head(:not_found) unless assignment
      redirect_to mission_path(anchor: "equipe"), notice: t("missions.team.unassigned", name: assignment.member.display_name)
    end

    def engagement
      @assignment = @mission.assignment_of(current_member)
      return head(:not_found) unless @assignment

      redirige_vers_react(id: @mission.id)
    end

    def accept
      return head(:not_found) unless @mission.assignment_of(current_member)
      unless params[:engagement] == "1"
        return redirect_to(my_semisto_path("/missions/#{@mission.id}/engagement"), alert: t("missions.engagement.tick_required"))
      end
      team.accept_engagement
      redirect_to mission_path(anchor: "kit"), notice: t("missions.engagement.welcome")
    end

    def link_project
      project = team.link_project(project_id: params[:project_id], create: params[:create] == "1")
      return redirect_to(mission_path(anchor: "equipe"), alert: t("missions.team.project_missing")) unless project
      redirect_to mission_path(anchor: "equipe"), notice: t("missions.team.project_linked", name: project.name)
    end

    def clear_flag
      return head(:not_found) unless can_review_hours?
      # Le référent ne dit pas ok à ses propres heures (`SemosFlag#own_for?`).
      return head(:not_found) unless team.clear_flag(params[:flag_id])
      redirect_to mission_path(anchor: "heures"), notice: t("missions.hours.cleared")
    rescue SemosFlag::OwnFlag => e
      redirect_to mission_path(anchor: "heures"), alert: e.message
    end

    def envelope
      return head(:not_found) unless can_review_hours?
      result = team.set_envelope(params[:hours_envelope], admin: admin_of_mission?)
      if result == MissionEquipe::ONLY_ENLARGE
        redirect_to mission_path(anchor: "heures"), alert: t("missions.hours.only_enlarge")
      elsif result
        redirect_to mission_path(anchor: "heures"), notice: t("missions.hours.envelope_updated")
      else
        redirect_to mission_path(anchor: "heures"), alert: @mission.errors.full_messages.to_sentence
      end
    end

    private

    def set_mission
      hub_ids = Mission.hub_ids_for(current_member)
      @admin_hub_ids = CarnetTeamMember.admin_hub_ids(current_member) & hub_ids
      @mission = Mission.where(hub_id: hub_ids).find_by(id: params[:id])
      head(:not_found) unless @mission && (@mission.publicly_visible? || admin_of_mission?)
    end

    def admin_of_mission? = @admin_hub_ids.include?(@mission.hub_id)

    # Dire ok à des heures demande un compte (la validation est signée par un
    # utilisateur) : le référent, ou un admin du hub.
    def can_review_hours? = team.can_review_hours?(admin: admin_of_mission?)

    def team = @team ||= MissionEquipe.new(@mission, current_member)

    def require_admin!
      head(:not_found) unless admin_of_mission?
    end

    def mission_path(anchor: nil) = my_semisto_path("/missions/#{@mission.id}#{"##{anchor}" if anchor}")

    def refuse_impersonation
      redirect_to my_semisto_path("/missions"), alert: t("missions.impersonation_refused") if impersonating?
    end
  end
end
