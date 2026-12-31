module MySemisto
  # 2026-11-04 — FOOD FOREST HEROES, étape 4 : la vie d'une mission.
  #   create_update / destroy_update → les nouvelles du mois (un mot, une
  #                       photo), par un Hero, le référent ou un admin ;
  #   pause / resume   → un Hero souffle sans quitter (trois mois au plus) ;
  #   renew            → « Je continue » : un rôle se redit tous les six mois ;
  #   handover         → le Hero passe le relais, avec un mot pour la suite ;
  #   remove           → un admin retire un Hero (motif privé, jamais affiché
  #                       aux membres : en public, il « a passé le relais ») ;
  #   complete         → un admin déclare la mission accomplie : merci à tous ;
  #   crest            → un admin fait générer l'écusson (étape 7, Magnific).
  class MissionLifeController < BaseController
    before_action :require_asbl_member!
    before_action :refuse_impersonation
    before_action :set_mission
    before_action :require_admin!, only: %i[remove complete crest]
    before_action :set_own_assignment, only: %i[pause resume renew handover]

    def create_update
      return head(:not_found) unless @mission.can_post_update?(current_member, admin: admin_of_mission?)
      update = @mission.updates.new(author: current_member, body: params[:body])
      update.photo.attach(params[:photo]) if params[:photo].present?
      if update.save
        redirect_to mission_path(anchor: "nouvelles"), notice: t("missions.updates.saved")
      else
        redirect_to mission_path(anchor: "nouvelles"), alert: update.errors.full_messages.to_sentence
      end
    end

    def destroy_update
      update = @mission.updates.find_by(id: params[:update_id])
      return head(:not_found) unless update && (update.author_id == current_member.id || admin_of_mission?)
      update.destroy!
      redirect_to mission_path(anchor: "nouvelles"), notice: t("missions.updates.deleted")
    end

    def pause
      date = Date.iso8601(params[:until].to_s) rescue nil
      if date && @assignment.update(paused_until: date)
        redirect_to mission_path, notice: t("missions.life.paused", date: l(date, format: :long))
      else
        redirect_to mission_path, alert: t("missions.life.pause_invalid")
      end
    end

    def resume
      @assignment.resume!
      redirect_to mission_path, notice: t("missions.life.resumed")
    end

    def renew
      @assignment.renew!
      redirect_to mission_path, notice: t("missions.life.renewed")
    end

    def handover
      @assignment.end!(kind: "handover", by: current_member, handover_note: params[:handover_note].to_s.first(2000))
      MissionMailer.handover(@assignment).deliver_later
      redirect_to mission_path, notice: t("missions.life.handed_over")
    end

    def remove
      assignment = @mission.assignments.active.find_by(id: params[:assignment_id])
      return head(:not_found) unless assignment
      assignment.end!(kind: "removed", by: current_member, reason: params[:reason].to_s.first(2000))
      redirect_to mission_path(anchor: "equipe"), notice: t("missions.life.removed", name: assignment.member.display_name)
    end

    def complete
      return redirect_to(mission_path) if @mission.completed?
      heroes = @mission.complete!(by: current_member)
      heroes.each { |a| MissionMailer.accomplished(a).deliver_later }
      redirect_to mission_path, notice: t("missions.life.completed")
    end

    # Étape 7 — un admin demande l'écusson de la mission à Magnific.
    def crest
      return redirect_to(mission_path(anchor: "ecusson"), alert: t("missions.crest.no_key")) unless Magnific::Client.configured?
      return redirect_to(mission_path(anchor: "ecusson")) if @mission.crest_status == "pending"
      if MissionCrest.new(@mission).start!
        redirect_to mission_path(anchor: "ecusson"), notice: t("missions.crest.started")
      else
        redirect_to mission_path(anchor: "ecusson"), alert: t("missions.crest.failed", error: @mission.crest_error)
      end
    end

    private

    def set_mission
      hub_ids = Mission.hub_ids_for(current_member)
      @admin_hub_ids = NotebookTeamMember.admin_hub_ids(current_member) & hub_ids
      @mission = Mission.where(hub_id: hub_ids).find_by(id: params[:id])
      head(:not_found) unless @mission && (@mission.publicly_visible? || admin_of_mission?)
    end

    def set_own_assignment
      @assignment = @mission.assignments.active.find_by(member: current_member)
      head(:not_found) unless @assignment
    end

    def admin_of_mission? = @admin_hub_ids.include?(@mission.hub_id)

    def require_admin!
      head(:not_found) unless admin_of_mission?
    end

    def mission_path(anchor: nil) = my_semisto_path("/missions/#{@mission.id}#{"##{anchor}" if anchor}")

    def refuse_impersonation
      redirect_to my_semisto_path("/missions"), alert: t("missions.impersonation_refused") if impersonating?
    end
  end
end
