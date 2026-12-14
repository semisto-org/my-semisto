module Api
  module V1
    # v2 : la modération des annonces du marché (`/app/marketplace/review`),
    # jumelle de `MySemisto::MarketplaceController#review`, `#approve` et
    # `#withdraw`, garde pour garde :
    #   · réservé aux membres de l'association (403 `not_a_member`) ;
    #   · modérateur (désigné, ou admin) d'un hub où l'on adhère, sinon 404 ;
    #   · la file : les annonces en ligne pas encore relues, des AUTRES membres ;
    #   · personne ne modère sa propre annonce (403 `own_listing`) ;
    #   · valider ou retirer ne vaut que pour une annonce en ligne (422
    #     `not_published`) ; retirer demande un motif, que l'auteur reçoit par
    #     e-mail (422 `reason_required`).
    # Valider verse une récompense Semos et retirer écrit à l'auteur : gestes de
    # l'écran seul (403 `screen_only` pour un jeton), refusés en prise d'identité
    # (403 `impersonation_refused`).
    class MyMarketplaceReviewController < BaseController
      # v2 : ouvert à la session du portail (espace membre), voir BaseController.
      serves_member_session!

      before_action -> { require_scope!(:projecto) }
      before_action :set_page
      before_action :require_moderator!
      before_action :require_writer!, only: %i[approve withdraw]
      before_action :set_listing, only: %i[approve withdraw]

      def index
        render json: { marketplace_review: @page.review_json }
      end

      def approve
        return unless guard_listing
        reward = @listing.validate_by!(@member)
        notice = I18n.t(reward ? "marketplace.moderation.approved_rewarded" : "marketplace.moderation.approved", name: @listing.member.display_name)
        render json: { marketplace_review: @page.review_json, notice: notice }
      end

      def withdraw
        return unless guard_listing
        reason = params[:withdrawal_reason].to_s.strip
        return render_error("reason_required", :unprocessable_content, field: "withdrawal_reason", message: I18n.t("marketplace.moderation.reason_required")) if reason.blank?
        @listing.withdraw_by!(@member, reason.first(2000))
        render json: { marketplace_review: @page.review_json, notice: I18n.t("marketplace.moderation.withdrawn", name: @listing.member.display_name) }
      end

      private

      def set_page
        @member = current_member
        return render_error("not_a_member", :forbidden) unless @member&.asbl_member?
        @page = MarketplaceListingPage.new(@member)
      end

      def require_moderator!
        return if performed?
        render_not_found if @page.moderated_hub_ids.empty?
      end

      def require_writer!
        return if performed?
        require_screen!
        return if performed?
        render_error("impersonation_refused", :forbidden, message: I18n.t("marketplace.impersonation_refused")) if impersonating?
      end

      def set_listing
        return if performed?
        @listing = @page.moderated(params[:id])
        render_not_found unless @listing
      end

      # Les deux refus qui précèdent tout geste, dans l'ordre de la v1.
      def guard_listing
        if @listing.authored_by?(@member)
          render_error("own_listing", :forbidden, message: I18n.t("marketplace.moderation.own_listing"))
          return false
        end
        unless @listing.published?
          render_error("not_published", :unprocessable_content, message: I18n.t("marketplace.moderation.not_published"))
          return false
        end
        true
      end
    end
  end
end
