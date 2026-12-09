module Api
  module V1
    # v2 : voter pour le Hero du mois (`/app/member/missions/hero-month`), jumeau
    # de `MySemisto::HeroesTogetherController#hero_month` et `#vote_hero_month`.
    # Les règles sont celles de `HeroOfTheMonth` et de la v1 : du 1er au 7, une
    # voix (changeable), pour quelqu'un qui a semé le mois écoulé, jamais pour
    # soi. Lire passe en prise d'identité ; voter est un geste du membre en son
    # nom, refusé (403 `impersonation_refused`).
    class MyHeroMonthController < BaseController
      # v2 : ouvert à la session du portail (espace membre), voir BaseController.
      serves_member_session!

      include MyMissionsAccess

      before_action :refuse_impersonation!, only: :vote

      def show
        data = @missions.hero_month(params[:hub_id])
        return render_not_found unless data
        render json: { hero_month: data }
      end

      def vote
        result = @missions.vote_hero_month(params[:hub_id], params[:candidate_id])
        return render_not_found unless result
        status, first, second = result
        if status == :refused
          return render_error(first, :unprocessable_content, message: second)
        end
        render json: { hero_month: @missions.hero_month(params[:hub_id]), notice: first }
      end
    end
  end
end
