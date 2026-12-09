module MySemisto
  # 2026-11-04 — FOOD FOREST HEROES, étape 8 : ensemble.
  #   thank        → un membre dit merci à un Hero d'une mission, avec un mot ;
  #   hero_month / vote_hero_month → le Hero du mois, voté par les membres du
  #                  1er au 7 (une voix, pas pour soi, sans geste d'admin) ;
  #   week         → « Ma semaine » (intention privée) et l'e-mail du lundi ;
  #   mentor       → un admin donne un parrain ou une marraine à un Hero.
  class HeroesTogetherController < BaseController
    before_action :require_asbl_member!
    before_action :refuse_impersonation, except: :hero_month
    before_action :set_hub_ids

    def thank
      mission = visible_mission or return head(:not_found)
      hero = mission.assignments.active.find_by(member_id: params[:to_member_id])&.member or return head(:not_found)
      thanks = MissionThank.new(mission: mission, from_member: current_member, to_member: hero, note: params[:note].to_s.first(280))
      if thanks.save
        redirect_to my_semisto_path("/missions/#{mission.id}#equipe"), notice: t("missions.together.thanked", name: hero.first_name.presence || hero.display_name)
      else
        redirect_to my_semisto_path("/missions/#{mission.id}#equipe"), alert: thanks.errors.full_messages.to_sentence
      end
    end

    def hero_month
      @hub = Hub.where(id: @hub_ids).find_by(id: params[:hub_id]) || Hub.where(id: @hub_ids).order(:name).first
      return head(:not_found) unless @hub
      return if redirige_vers_react(hub_id: @hub.id)

      @hubs = Hub.where(id: @hub_ids).order(:name).to_a
      @hero_month = HeroOfTheMonth.new(@hub)
      @my_vote = @hero_month.vote_of(current_member)
    end

    def vote_hero_month
      hub = Hub.where(id: @hub_ids).find_by(id: params[:hub_id]) or return head(:not_found)
      hero_month = HeroOfTheMonth.new(hub)
      candidate = hero_month.candidates.find { _1.id == params[:candidate_id].to_i }
      return redirect_to(hero_month_path(hub), alert: t("missions.together.vote_closed")) unless hero_month.open? && candidate
      return redirect_to(hero_month_path(hub), alert: t("missions.together.vote_self")) if candidate == current_member
      hero_month.vote!(current_member, candidate)
      redirect_to hero_month_path(hub), notice: t("missions.together.voted", name: candidate.display_name)
    end

    def week
      attrs = {}
      if params.key?(:week_intention)
        text = params[:week_intention].to_s.strip.first(500).presence
        attrs.merge!(week_intention: text, week_intention_on: text && Date.current)
      end
      attrs[:heroes_weekly_email] = params[:heroes_weekly_email] == "1" if params.key?(:heroes_weekly_email)
      current_member.update!(attrs) if attrs.any?
      redirect_to my_semisto_path("/missions/journey#semaine"), notice: t("missions.together.week_saved")
    end

    def mentor
      mission = visible_mission or return head(:not_found)
      return head(:not_found) unless @admin_hub_ids.include?(mission.hub_id)
      assignment = mission.assignments.live.find_by(id: params[:assignment_id]) or return head(:not_found)
      mentor = params[:mentor_id].present? ? Member.where(id: MissionAssignment.active.select(:member_id)).find_by(id: params[:mentor_id]) : nil
      return redirect_to(my_semisto_path("/missions/#{mission.id}#equipe"), alert: t("missions.together.mentor_invalid")) if params[:mentor_id].present? && (mentor.nil? || mentor.id == assignment.member_id)
      assignment.update!(mentor: mentor)
      redirect_to my_semisto_path("/missions/#{mission.id}#equipe"), notice: t("missions.together.mentor_saved")
    end

    private

    def set_hub_ids
      @hub_ids = Mission.hub_ids_for(current_member)
      @admin_hub_ids = CarnetTeamMember.admin_hub_ids(current_member) & @hub_ids
    end

    def visible_mission
      mission = Mission.where(hub_id: @hub_ids).find_by(id: params[:id])
      mission if mission && (mission.publicly_visible? || @admin_hub_ids.include?(mission.hub_id))
    end

    def hero_month_path(hub) = my_semisto_path("/missions/hero-du-mois?hub_id=#{hub.id}")

    def refuse_impersonation
      redirect_to my_semisto_path("/missions"), alert: t("missions.impersonation_refused") if impersonating?
    end
  end
end
