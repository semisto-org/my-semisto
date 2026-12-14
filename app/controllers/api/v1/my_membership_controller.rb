module Api
  module V1
    # v2 : « Mon adhésion », le troisième onglet de « Mon profil »
    # (`MemberMembershipScreen`), ce que rend l'écran My Semisto
    # `MySemisto::MembershipController` :
    #   GET  /my/membership                     → mes adhésions, leur cotisation, les AG
    #   POST /my/membership/full_member_request → devenir membre effectif
    #
    # Comme la v1 (`require_asbl_member!`) : sans fiche membre, 404 `no_member` ;
    # une fiche qui n'adhère pas à l'association, 403 `not_a_member`, sauf en
    # prise d'identité. Un jeton doit porter `projecto`.
    #
    # L'argent et la gouvernance sont des gestes de l'écran : un jeton Bearer
    # lit l'adhésion sans le lien de paiement, et ne dépose pas de demande (403
    # `screen_only`). La prise d'identité lit l'adhésion, avec le lien de
    # paiement, mais ne demande pas à devenir effectif au nom de la personne
    # (403 `impersonation_refused`) : c'est une candidature à l'AG.
    class MyMembershipController < BaseController
      # v2 : ouvert à la session du portail (espace membre), voir BaseController.
      serves_member_session!

      before_action -> { require_scope!(:projecto) }
      before_action :load_member
      before_action :require_screen!, only: :full_member_request

      def show
        render json: { member_membership: screen }
      end

      def full_member_request
        if impersonating?
          return render_error("impersonation_refused", :forbidden, message: I18n.t("my_semisto.membership.impersonation_refused"))
        end
        motivation = params[:motivation]
        return render_error("invalid", :unprocessable_content) unless motivation.nil? || motivation.is_a?(String)

        enrollment = @member.member_enrollments.associatives.find_by(id: params[:enrollment_id])
        return render_error("not_found", :not_found) unless enrollment

        _request, notice = EffectifRequest.submit!(enrollment, motivation: motivation)
        render json: { member_membership: screen, notice: notice }
      rescue EffectifRequest::Refused => e
        render_error(e.code, :unprocessable_content, message: e.message, **(e.field ? { fields: { e.field => [ e.message ] } } : {}))
      end

      private

      def screen
        MemberMembershipScreen.new(@member, pay_links: screen_session?,
                                            assembly_prefix: Adresse.portail_dedie?(request.host) ? "" : "/my",
                                            impersonation: impersonating?).as_json
      end

      def load_member
        return if performed?
        @member = current_member
        return render_error("no_member", :not_found) unless @member
        render_error("not_a_member", :forbidden) unless impersonating? || @member.asbl_member?
      end
    end
  end
end
