module MySemisto
  # 2026-11-04 — FOOD FOREST HEROES, étape 9 : « Mon positionnement ». Le
  # questionnaire du Welcome Day (le même que le formulaire Tally), rempli ou
  # corrigé par le membre ; il nourrit « Pour toi » sur la page des missions
  # et, s'il le veut, les alertes des nouvelles missions de ses chantiers.
  # Page personnelle : en prise d'identité, un admin la lit sans l'écrire.
  class HeroProfileController < BaseController
    before_action :require_asbl_member!

    def show
      return if redirige_vers_react

      @profile = HeroProfile.new(current_member)
    end

    def update
      return redirect_to(my_semisto_path("/missions/positioning"), alert: t("missions.impersonation_refused")) if impersonating?
      @profile = HeroProfile.new(current_member)
      if @profile.assign(params.permit(:path, :time, :duration, *HeroProfile::TEXTS, chantiers: []))
        @profile.save!
        current_member.update!(hero_alerts: params[:hero_alerts] == "1")
        redirect_to my_semisto_path("/missions"), notice: t("missions.positioning.saved")
      else
        flash.now[:alert] = t("missions.positioning.too_many", max: HeroProfile::MAX_CHANTIERS)
        render :show, status: :unprocessable_entity
      end
    end
  end
end
