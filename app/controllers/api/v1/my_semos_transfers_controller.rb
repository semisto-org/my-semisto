module Api
  module V1
    # v2 : « Envoyer des Semos » (`/app/semos/send`), jumeau de l'écran My Semisto
    # `MySemisto::SemosTransfersController` : payer un autre membre pour un
    # service lié aux plantes (D17 b, P33, P34, P50, ISC-1609).
    #
    #   GET  /my/semos/transfer   ce qu'il faut pour remplir le formulaire : le solde,
    #                             ce qui peut partir (découvert compris), l'état du
    #                             portefeuille et les membres à qui envoyer ;
    #   POST /my/semos/transfers  l'envoi, IMMÉDIAT ET DÉFINITIF (P33).
    #
    # Aucune règle n'est réécrite ici : le destinataire, le montant au centième,
    # l'objet obligatoire et le plancher sont vérifiés par `Semos::Transfer` et
    # `Semos::Ledger`, exactement comme pour l'écran v1. Les gardes sont les
    # siennes, plus deux propres à l'API :
    #   · réservé aux membres de l'association (`require_asbl_member!`), et
    #     seulement à qui a un portefeuille (la v1 renvoie sinon à « Mes Semos ») ;
    #   · la case de confirmation est exigée (`confirm`), comme la v1 ;
    #   · en prise d'identité, on voit la page mais on n'envoie pas (P50) ;
    #   · l'argent qui part est un geste de l'ÉCRAN : refusé à un jeton Bearer
    #     (`require_screen!`, 403 `screen_only`), comme le dit déjà l'API Semos
    #     en lecture (`SemosWalletsController`) ;
    #   · un envoi ne part qu'une fois : l'écran envoie une clé `Idempotency-Key`
    #     par formulaire rempli ; la rejouer (double appui, nouvel essai après une
    #     réponse perdue) rend le premier résultat sans rien écrire
    #     (`SemosTransferRequest`).
    class MySemosTransfersController < BaseController
      # v2 : ouvert à la session du portail (espace membre), voir BaseController.
      serves_member_session!

      before_action -> { require_scope!(:projecto) }
      before_action :load_context

      def show
        render json: { my_semos_transfer: {
          status: @wallet.status,
          balance_cents: @wallet.balance_cents,
          spendable_cents: [ @wallet.balance_cents - @wallet.floor_cents.to_i, 0 ].max,
          memo_max: ::Semos::Transfer::MEMO_MAX,
          recipients: @recipients.map { recipient_json(_1) }
        } }
      end

      def create
        require_screen!
        return if performed?
        return render_error("impersonation_refused", :forbidden, message: t("impersonation_refused")) if impersonating?
        unless ActiveModel::Type::Boolean.new.cast(params[:confirm])
          return render_error("confirm_required", :unprocessable_content, message: t("confirm_required"))
        end
        key = request.headers["Idempotency-Key"].to_s
        unless key.match?(SemosTransferRequest::KEY_FORMAT)
          return render_error("idempotency_key_required", :unprocessable_content, message: t("idempotency_key_required"))
        end
        replayed = previous_request(key)
        return render_sent(replayed.semos_entry, status: :ok) if replayed

        recipient = @recipients.find { _1.id == params[:recipient_id].to_i }
        entry = ActiveRecord::Base.transaction do
          ::Semos::Transfer.transfer!(from: @member, to: recipient, amount: params[:amount].to_s, memo: params[:memo].to_s).tap do |posted|
            SemosTransferRequest.create!(member: @member, key: key, semos_entry: posted)
          end
        end
        render_sent(entry, status: :created)
      rescue ActiveRecord::RecordNotUnique
        # A concurrent replay of the same key committed first: its entry is the answer.
        render_sent(previous_request(key).semos_entry, status: :ok)
      rescue ::Semos::Ledger::Error => e
        # A concurrent replay can be refused (the floor, once the first send has
        # left) after the first one committed: the first result is its answer.
        replayed = previous_request(key)
        return render_sent(replayed.semos_entry, status: :ok) if replayed
        render_error("transfer_refused", :unprocessable_content, message: e.message.upcase_first)
      end

      private

      def load_context
        return if performed?
        @member = current_member
        return render_error("asbl_members_only", :forbidden) unless @member&.asbl_member?

        @wallet = SemosAccount.wallet_of(@member)
        return render_error("no_wallet", :not_found) unless @wallet

        @recipients = ::Semos::Transfer.recipients_for(@member).with_attached_avatar_image.to_a
      end

      def previous_request(key) = SemosTransferRequest.previous(@member, key)

      def render_sent(entry, status:)
        recipient = entry.credit_account.member
        render json: { my_semos_transfer: {
          entry_id: entry.id,
          amount_cents: entry.amount_cents,
          recipient_name: recipient.name,
          message: t("sent", amount: ::Semos.amount(entry.amount_cents), name: recipient.name)
        } }, status: status
      end

      def recipient_json(member)
        {
          id: member.id,
          name: member.name,
          city: member.city.presence,
          initials: helpers.my_semisto_initials(member),
          color: helpers.my_semisto_avatar_color(member),
          avatar_url: member.avatar_image.attached? ? Rails.application.routes.url_helpers.rails_blob_path(member.avatar_image, only_path: true) : nil
        }
      end

      def t(key, **opts) = I18n.t("my_semisto.semos_transfers.#{key}", **opts)
      def helpers = ApplicationController.helpers
    end
  end
end
