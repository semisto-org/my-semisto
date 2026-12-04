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
      assignment = @mission.assignments.new(member: member, assigned_by: current_member)
      if assignment.save
        attach_to_project(member)
        MissionMailer.assigned(assignment).deliver_later
        fill_if_complete
        redirect_to mission_path(anchor: "equipe"), notice: t("missions.team.assigned", name: member.display_name)
      else
        redirect_to mission_path(anchor: "equipe"), alert: assignment.errors.full_messages.to_sentence
      end
    end

    # Un appel pas encore accepté se retire sans laisser de trace ; le départ
    # d'un Hero (raison, relais) vient à l'étape 4.
    def unassign
      assignment = @mission.assignments.pending.find_by(id: params[:assignment_id])
      return head(:not_found) unless assignment
      assignment.destroy!
      redirect_to mission_path(anchor: "equipe"), notice: t("missions.team.unassigned", name: assignment.member.display_name)
    end

    def engagement
      @assignment = @mission.assignment_of(current_member)
      head(:not_found) unless @assignment
    end

    def accept
      assignment = @mission.assignment_of(current_member)
      return head(:not_found) unless assignment
      unless params[:engagement] == "1"
        return redirect_to(my_semisto_path("/missions/#{@mission.id}/engagement"), alert: t("missions.engagement.tick_required"))
      end
      assignment.accept! if assignment.pending?
      attach_to_project(current_member)
      redirect_to mission_path(anchor: "kit"), notice: t("missions.engagement.welcome")
    end

    def link_project
      project = if params[:create] == "1"
        create_project!
      else
        Project.where(hub_id: @mission.hub_id).find_by(id: params[:project_id])
      end
      return redirect_to(mission_path(anchor: "equipe"), alert: t("missions.team.project_missing")) unless project
      @mission.update!(project: project)
      @mission.assignments.live.includes(:member).each { attach_to_project(_1.member) }
      redirect_to mission_path(anchor: "equipe"), notice: t("missions.team.project_linked", name: project.name)
    end

    def clear_flag
      return head(:not_found) unless can_review_hours?
      flag = SemosFlag.pending.where(kind: "mission_envelope", hub_id: @mission.hub_id)
                      .where(timesheet_id: @mission.contributions.sheets.map(&:id)).find_by(id: params[:flag_id])
      return head(:not_found) unless flag
      # Le référent ne dit pas ok à ses propres heures (`SemosFlag#own_for?`).
      return redirect_to(mission_path(anchor: "heures"), alert: SemosFlag::OwnFlag.new.message) if flag.own_for?(current_member.user)
      flag.clear!(by: current_member.user)
      redirect_to mission_path(anchor: "heures"), notice: t("missions.hours.cleared")
    end

    def envelope
      return head(:not_found) unless can_review_hours?
      hours = params[:hours_envelope].to_s.tr(",", ".").to_d
      if !admin_of_mission? && @mission.hours_envelope && hours < @mission.hours_envelope
        return redirect_to(mission_path(anchor: "heures"), alert: t("missions.hours.only_enlarge"))
      end
      if @mission.update(hours_envelope: hours)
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
    def can_review_hours? = current_member.user.present? && (admin_of_mission? || @mission.referent?(current_member))

    def require_admin!
      head(:not_found) unless admin_of_mission?
    end

    def fill_if_complete
      @mission.update!(status: "filled") if @mission.open? && @mission.reload.free_places.zero?
    end

    # Le Hero entre dans le projet de la mission pour y pointer ses heures :
    # un compte est créé au besoin (comme une invitation au projet).
    def attach_to_project(member)
      return unless @mission.project && current_member.user
      ProjectInvitation.new(project: @mission.project, hub: @mission.hub, inviter: current_member.user)
                       .call(user_ids: [ member.user&.id ].compact, emails: member.user ? [] : [ member.email ])
    end

    def create_project!
      creator = current_member.user
      return nil unless creator
      project = @mission.hub.projects.create!(name: @mission.title.first(100), kind: "circle", access: "invite_only", creator: creator)
      project.project_memberships.find_or_create_by!(user: creator)
      (Project.default_tools(@mission.hub) - project.tools.pluck(:kind)).each { |kind| project.install_tool!(kind: kind, creator: creator) }
      project
    end

    def mission_path(anchor: nil) = my_semisto_path("/missions/#{@mission.id}#{"##{anchor}" if anchor}")

    def refuse_impersonation
      redirect_to my_semisto_path("/missions"), alert: t("missions.impersonation_refused") if impersonating?
    end
  end
end
