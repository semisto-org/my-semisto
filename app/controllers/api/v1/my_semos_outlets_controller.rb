module Api
  module V1
    # v2 : un débouché des pôles dans la marketplace, et l'achat, jumeaux de
    # l'écran My Semisto `MySemisto::SemosOutletsController` (`show`, `buy`) :
    #
    #   GET  /my/semos/outlets/:id            le débouché, l'état de l'achat et
    #                                         les bons du membre (`SemosOutletScreen`) ;
    #   POST /my/semos/outlets/:id/purchases  acheter : les Semos partent tout
    #                                         de suite, le bon est à présenter au pôle (P33).
    #
    # La logique d'achat (plafond, stock, plancher, verrou) reste toute dans
    # `Semos::Purchase`. Les gardes sont celles de la v1, plus celles de l'API :
    #   · réservé aux membres de l'association ;
    #   · la case de confirmation est exigée (`confirm`) ;
    #   · en prise d'identité, on voit la page mais on n'achète pas (P50) ;
    #   · l'argent qui part est un geste de l'ÉCRAN (`require_screen!`) ;
    #   · un achat ne part qu'une fois : l'écran envoie une clé
    #     `Idempotency-Key` par formulaire rempli ; l'écriture et la clé
    #     (`SemosTransferRequest`, comme l'envoi de Semos et « Reçu » dans la
    #     marketplace) s'écrivent dans la même transaction, et un rejeu rend le
    #     premier bon sans rien écrire.
    class MySemosOutletsController < BaseController
      # v2 : ouvert à la session du portail (espace membre), voir BaseController.
      serves_member_session!

      before_action -> { require_scope!(:projecto) }
      before_action :load_screen

      def show
        render json: { my_semos_outlet: @screen.as_json }
      end

      def buy
        require_screen!
        return if performed?
        return render_error("impersonation_refused", :forbidden, message: t("impersonation_refused")) if impersonating?
        return render_error("confirm_required", :unprocessable_content, message: t("confirm_required")) unless ActiveModel::Type::Boolean.new.cast(params[:confirm])
        key = request.headers["Idempotency-Key"].to_s
        unless key.match?(SemosTransferRequest::KEY_FORMAT)
          return render_error("idempotency_key_required", :unprocessable_content, message: I18n.t("my_semisto.semos_transfers.idempotency_key_required"))
        end
        return replay(key) if previous_request(key)
        return render_error("no_wallet", :not_found) unless @screen.wallet

        voucher = ActiveRecord::Base.transaction do
          ::Semos::Purchase.buy!(member: @member, outlet: @screen.outlet, quantity: params[:quantity]).tap do |bought|
            SemosTransferRequest.create!(member: @member, key: key, semos_entry: bought.entry)
          end
        end
        bought(voucher, status: :created)
      rescue ActiveRecord::RecordNotUnique
        replay(key)
      rescue ::Semos::Ledger::Error => e
        # A concurrent replay refused (stock, cap, floor) once the first one committed.
        return replay(key) if previous_request(key)
        render_error("purchase_refused", :unprocessable_content, message: e.message.upcase_first)
      end

      private

      def load_screen
        return if performed?
        @member = current_member
        return render_error("asbl_members_only", :forbidden) unless @member&.asbl_member?
        @screen = SemosOutletScreen.new(@member, params[:id])
        render_error("not_found", :not_found) unless @screen.found?
      end

      def previous_request(key) = SemosTransferRequest.previous(@member, key)

      # The first result of a key already served, only if it bought THIS outlet.
      def replay(key)
        source = previous_request(key)&.semos_entry&.source
        return render_error("idempotency_key_reused", :conflict) unless source.is_a?(SemosRedemption) && source.outlet_id == @screen.outlet.id
        bought(source, status: :ok)
      end

      def bought(voucher, status:)
        outlet = @screen.outlet
        codes = voucher.promo_codes.order(:id).pluck(:code)
        message = if codes.any?
          t("bought_promo", count: codes.size, codes: codes.to_sentence, activity: outlet.training_type.name)
        else
          t("bought", code: voucher.code, pole: outlet.pole.label)
        end
        screen = SemosOutletScreen.new(@member, outlet.id)
        render json: { my_semos_outlet: screen.as_json, purchase: { code: voucher.code, message: message } }, status: status
      end

      def t(key, **) = I18n.t("my_semisto.semos_outlets.#{key}", **)
    end
  end
end
