module MySemisto
  # 2026-11-03 — LES MISSIONS DES FOOD FOREST HEROES (Michael), étape 1.
  #   index → les missions du hub : à pourvoir, en cours, accomplies, filtrables
  #           par chantier et cherchables ; les admins voient aussi les archives ;
  #   show  → une mission : photos légendées, résultats, indicateurs, et les
  #           « Ça m'intéresse » avec leur petit mot ;
  #   new/create, edit/update → les admins du hub seuls ;
  #   interest / withdraw_interest → lever la main, la baisser.
  #
  # Dire « Ça m'intéresse » est un geste personnel : en prise d'identité, un
  # admin lit les pages mais n'écrit rien à la place du membre.
  class MissionsController < BaseController
    before_action :require_asbl_member!
    before_action :refuse_impersonation, only: %i[create update interest withdraw_interest]
    before_action :set_hub_ids
    before_action :require_admin!, only: %i[new create edit update]
    before_action :set_mission, only: %i[show edit update interest withdraw_interest]
    before_action :set_referent_candidates, only: %i[new create edit update]

    def index
      @category = params[:category].presence_in(Mission::CATEGORIES)
      @q = params[:q].to_s.strip.first(100)
      scope = Mission.where(hub_id: @hub_ids).in_category(@category).matching(@q)
                     .includes(:interests, crest_attachment: :blob, photos: { image_attachment: :blob })
      @missions = scope.publicly_visible.for_listing.to_a
      @open = @missions.select(&:open?)
      @filled = @missions.select(&:filled?)
      @completed = @missions.select(&:completed?)
      # Étape 5 — les idées proposées, lues par tous, les plus soutenues d'abord.
      @proposed = scope.where(status: "proposed").includes(:votes, :created_by).to_a
                       .sort_by { |m| [ -m.votes.size, -m.created_at.to_i ] }
      @archived = admin? ? scope.where(status: "archived").for_listing.to_a : []
      # Étape 8 — le rendez-vous de la semaine : le fil, le défi, le Hero du mois.
      @week = HeroesWeek.new(@hub_ids)
      @heroes_of_month = Hub.where(id: @hub_ids).order(:name).map { HeroOfTheMonth.new(_1) }
      # Étape 9 — « Pour toi », d'après « Mon positionnement ».
      @profile = HeroProfile.new(current_member)
      @for_you = @profile.for_you(@open)
    end

    def show
      @interest = @mission.interest_of(current_member)
      @admin = admin_of?(@mission)
      @assignment = @mission.assignment_of(current_member)
      @can_thank = !impersonating?
      @can_review = current_member.user.present? && (@admin || @mission.referent?(current_member))
      return unless @admin
      # Ceux qui ont levé la main d'abord, puis les membres du hub.
      taken = @mission.assignments.select(&:live?).map(&:member_id)
      interested = @mission.interests.map(&:member)
      @assign_candidates = (interested + hub_members(@mission.hub_id)).uniq.reject { taken.include?(_1.id) }
      @project_candidates = Project.where(hub_id: @mission.hub_id).active.where(is_template: false).order(:name).to_a
    end

    def new
      @mission = Mission.new(hub_id: @admin_hub_ids.first, places: 1)
      @mission.referent = Mission.default_referent_for(@mission.hub)
    end

    def create
      @mission = Mission.new(mission_params.merge(hub_id: chosen_hub_id, created_by: current_member))
      @mission.assign_rows(**row_params)
      if @mission.save
        remember_default_referent
        redirect_to my_semisto_path("/missions/#{@mission.id}"), notice: t("missions.flash.created")
      else
        render :new, status: :unprocessable_entity
      end
    end

    def edit; end

    def update
      @mission.assign_attributes(mission_params)
      @mission.assign_rows(**row_params)
      if @mission.save
        remember_default_referent
        redirect_to my_semisto_path("/missions/#{@mission.id}"), notice: t("missions.flash.updated")
      else
        render :edit, status: :unprocessable_entity
      end
    end

    def interest
      return redirect_to(mission_path, alert: t("missions.interest.closed")) unless @mission.open?
      interest = @mission.interests.find_or_initialize_by(member: current_member)
      interest.note = params[:note]
      if interest.save
        badge = WelcomeQuest.new(current_member).award_if_complete!
        redirect_to mission_path, notice: t(badge&.previously_new_record? ? "missions.quest.badge_won" : "missions.interest.saved")
      else
        redirect_to mission_path, alert: interest.errors.full_messages.to_sentence
      end
    end

    def withdraw_interest
      @mission.interests.where(member: current_member).destroy_all
      redirect_to mission_path, notice: t("missions.interest.withdrawn")
    end

    private

    def set_hub_ids
      @hub_ids = Mission.hub_ids_for(current_member)
      @admin_hub_ids = CarnetTeamMember.admin_hub_ids(current_member) & @hub_ids
    end

    def admin? = @admin_hub_ids.any?
    def admin_of?(mission) = @admin_hub_ids.include?(mission.hub_id)
    helper_method :admin?

    def require_admin!
      head(:not_found) unless admin?
    end

    # Un membre lit les missions publiques de ses hubs ; l'admin du hub lit
    # aussi les archivées et les propositions. Ne corrige que l'admin.
    def set_mission
      @mission = Mission.where(hub_id: @hub_ids).find_by(id: params[:id])
      return head(:not_found) unless @mission
      return head(:not_found) if !@mission.member_visible? && !admin_of?(@mission)
      head(:not_found) if action_name.in?(%w[edit update]) && !admin_of?(@mission)
    end

    # Le référent : un membre d'un hub que l'admin administre.
    def set_referent_candidates
      @referent_candidates = hub_members(@admin_hub_ids)
    end

    def hub_members(hub_ids)
      Member.where(id: MemberEnrollment.associatives.where(hub_id: hub_ids).select(:member_id))
            .or(Member.where(id: User.joins(:memberships).where(memberships: { hub_id: hub_ids }).select(:member_id)))
            .order(:name).to_a
    end

    def chosen_hub_id
      wanted = params.dig(:mission, :hub_id).to_i
      @admin_hub_ids.include?(wanted) ? wanted : @admin_hub_ids.first
    end

    # « Référent par défaut des missions du hub » : la case du formulaire nomme
    # le référent choisi pour toutes les missions à venir sans référent.
    def remember_default_referent
      return unless params.dig(:mission, :default_referent) == "1" && @mission.referent
      Mission.set_default_referent!(@mission.hub, @mission.referent)
    end

    def mission_params
      params.fetch(:mission, {}).permit(*Mission::EDITABLE_ATTRIBUTES)
    end

    # Le formulaire envoie toujours `rows_sent` : ses lignes vides veulent dire
    # « plus rien », pas « pas touché ».
    def row_params
      rows = params.fetch(:mission, {})
      return {} unless rows[:rows_sent].present?
      { outcomes: rows[:outcomes] || {}, indicators: rows[:indicators] || {}, photos: rows[:photos] || {} }
    end

    def mission_path = my_semisto_path("/missions/#{@mission.id}")

    def refuse_impersonation
      redirect_to my_semisto_path("/missions"), alert: t("missions.impersonation_refused") if impersonating?
    end
  end
end
