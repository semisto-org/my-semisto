module Api
  module V1
    # v2 : la charte des Semos, et les deux gestes qui l'acceptent, jumeaux de
    # l'écran My Semisto `MySemisto::SemosController` (`charter`, `activate`,
    # `accept`) :
    #
    #   GET  /my/semos/charter             la charte en vigueur, article par
    #                                      article, la version que le membre a
    #                                      acceptée, et le geste qu'elle attend
    #                                      de lui (`activate`, `accept` ou rien) ;
    #   POST /my/semos/activation          activer son portefeuille, c'est
    #                                      accepter la charte (article 12) ;
    #   POST /my/semos/charter_acceptance  accepter une nouvelle version.
    #
    # La règle est celle de `Semos::Wallet` (`activate!`, `accept_charter!`),
    # inchangée : la version lue voyage avec le geste (`charter_version`), un
    # texte changé entre-temps est refusé. Les gardes sont celles de la v1, plus
    # celles de l'API :
    #   · réservé aux membres de l'association (`MesSemos#reserve?`) ;
    #   · la case « J'ai lu la charte » est exigée (`confirm`) ;
    #   · accepter est un geste personnel : refusé en prise d'identité (P50) ;
    #   · c'est un geste de l'ÉCRAN : l'activation crédite le portefeuille et
    #     l'accord engage la personne, un jeton Bearer ne le fait pas à sa place
    #     (`require_screen!`, 403 `screen_only`).
    class MySemosCharterController < BaseController
      # v2 : ouvert à la session du portail (espace membre), voir BaseController.
      serves_member_session!

      before_action :load_semos
      before_action :require_gesture!, only: %i[activate accept]

      def show
        render json: { my_semos_charter: charter_json }
      end

      def activate
        ::Semos::Wallet.activate!(@semos.member, accepted_version: params[:charter_version])
        done(I18n.t("my_semisto.semos.activated"), :created)
      rescue ::Semos::Ledger::Refused => e
        render_error("charter_refused", :unprocessable_content, message: e.message.upcase_first)
      end

      def accept
        ::Semos::Wallet.accept_charter!(@semos.member, accepted_version: params[:charter_version])
        done(I18n.t("my_semisto.semos.accepted"), :ok)
      rescue ::Semos::Ledger::Refused => e
        render_error("charter_refused", :unprocessable_content, message: e.message.upcase_first)
      end

      private

      def load_semos
        return if performed?
        @semos = MesSemos.new(current_member)
        return render_error("asbl_members_only", :forbidden) if @semos.reserve?
        render_error("not_open", :not_found, message: I18n.t("my_semisto.semos.not_open")) unless @semos.charter
      end

      def require_gesture!
        return if performed?
        require_screen!
        return if performed?
        return render_error("impersonation_refused", :forbidden, message: I18n.t("my_semisto.semos.impersonation_refused")) if impersonating?
        return if ActiveModel::Type::Boolean.new.cast(params[:confirm])
        render_error("confirm_required", :unprocessable_content, message: I18n.t("my_semisto.semos.confirm_required"))
      end

      def done(message, status)
        @semos = MesSemos.new(current_member)
        render json: { my_semos_charter: charter_json, message: message }, status: status
      end

      def charter_json
        charter = @semos.charter
        acceptance = SemosCharterAcceptance.latest_for(@semos.member)
        {
          title: charter.title,
          version: charter.version,
          articles: charter.articles.map { { number: _1.number, title: _1.title, body: _1.body } },
          accepted: acceptance && { version: acceptance.version, on: acceptance.accepted_at.to_date,
                                    text: I18n.t("my_semisto.semos.accepted_on", version: acceptance.version, date: I18n.l(acceptance.accepted_at.to_date, format: "%-d %B %Y")) },
          gesture: gesture,
          initial_credit_cents: (initial_credit_cents if gesture == "activate")
        }
      end

      # Ce que la charte attend du membre, comme « Mes Semos » v1 : l'activer
      # (pas de portefeuille), accepter sa nouvelle version, ou rien.
      def gesture
        if @semos.wallet.nil? then "activate"
        elsif ::Semos::Wallet.needs_acceptance?(@semos.member) then "accept"
        end
      end

      # Le crédit d'activation ne s'annonce qu'à qui n'a jamais eu de portefeuille.
      def initial_credit_cents = @semos.as_json.dig(:activation, :initial_credit_cents)
    end
  end
end
