module Api
  module V1
    # v2 : « Ma carte de membre » (`MemberCardScreen`), ce que rend l'écran My
    # Semisto `MySemisto::MemberCardController` :
    #   GET   /my/card → la carte (recto, verso) et les choix « À ton image »
    #   PATCH /my/card → plante, couleur de fruit, phrase, et ce que montre le verso
    #
    # Comme la v1 (`require_asbl_member!`) : sans fiche membre, 404 `no_member` ;
    # une fiche qui n'adhère pas à l'association, 403 `not_a_member`, sauf en
    # prise d'identité, qui lit la carte sans pouvoir la changer (403
    # `impersonation_refused`, « une carte se fait à l'image de son membre »).
    # Un jeton doit porter `projecto`, comme l'accueil membre.
    class MyMemberCardController < BaseController
      # v2 : ouvert à la session du portail (espace membre), voir BaseController.
      serves_member_session!

      before_action -> { require_scope!(:projecto) }
      before_action :load_member

      CHOICES = %w[card_plant card_fruit card_phrase].freeze
      SWITCHES = %w[card_show_stamps card_show_semos].freeze

      def show
        render json: { member_card: screen }
      end

      def update
        if impersonating?
          return render_error("impersonation_refused", :forbidden, message: I18n.t("my_semisto.card.impersonation_refused"))
        end

        attrs = params.permit(*CHOICES, *SWITCHES).to_h
        valid = attrs.all? { |key, value| SWITCHES.include?(key) ? [ true, false ].include?(value) : value.nil? || value.is_a?(String) }
        return render_error("invalid", :unprocessable_content) unless valid

        unless @member.update(attrs)
          return render_error("invalid", :unprocessable_content, message: @member.errors.full_messages.to_sentence,
                                                                 fields: @member.errors.to_hash(true).transform_keys(&:to_s))
        end
        render json: { member_card: screen, notice: I18n.t("my_semisto.card.saved") }
      end

      private

      def screen
        MemberCardScreen.new(@member, directory_url: directory_url, impersonation: impersonating?).as_json
      end

      # La fiche de l'annuaire du portail, comme `my_semisto_card_profile_url` :
      # sur l'hôte dédié du portail, sans le préfixe /my.
      def directory_url
        prefix = Address.dedicated_portal?(request.host) ? "" : "/my"
        "#{request.base_url}#{prefix}/directory/#{@member.id}"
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
