module MySemisto
  # 2026-11-04 — LA CARTE DE MEMBRE animée (refonte « forêt comestible ») :
  # elle bouge quand on la penche, se retourne d'un geste, et se fait à
  # l'image du membre (plante, couleur de fruit, phrase, verso).
  class MemberCardController < BaseController
    before_action :require_asbl_member!

    def show
      return if redirige_vers_react

      @member = current_member
      @card = MemberCard.new(@member)
    end

    def update
      @member = current_member
      if impersonating?
        return redirect_to my_semisto_path("/card"), alert: t("my_semisto.card.impersonation_refused")
      end
      if @member.update(card_params)
        redirect_to my_semisto_path("/card"), notice: t("my_semisto.card.saved")
      else
        @card = MemberCard.new(@member)
        flash.now[:alert] = @member.errors.full_messages.to_sentence
        render :show, status: :unprocessable_entity
      end
    end

    private

    def card_params
      params.require(:member).permit(:card_plant, :card_fruit, :card_phrase, :card_show_stamps, :card_show_semos)
    end
  end
end
