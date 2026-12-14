module MySemisto
  # Semos (epic #826, D17 b, P33, P34, P50, ISC-1609) — « Envoyer des Semos »
  # dans My Semisto : payer un autre membre pour un service lié aux plantes.
  #   new    → le formulaire : à qui (les membres de l'annuaire au portefeuille
  #            ouvert), combien, pour quoi, et la case de confirmation.
  #   create → l'envoi, immédiat et définitif (P33) — refusé sans la case.
  #
  # Envoyer est un geste personnel : en prise d'identité (P50), un admin voit
  # la page mais ne peut pas envoyer à la place du membre.
  class SemosTransfersController < BaseController
    before_action :require_asbl_member!
    before_action :load_context

    def new
      return redirect_to(my_semisto_semos_path) unless @wallet
      return if redirige_vers_react

      @recipient_id = params[:a].to_i if params[:a].present?
    end

    def create
      return redirect_to(my_semisto_semos_path) unless @wallet
      @recipient_id = params[:recipient_id].to_i
      @amount = params[:amount].to_s
      @memo = params[:memo].to_s
      return refuse(t("my_semisto.semos_transfers.impersonation_refused")) if impersonating?
      return refuse(t("my_semisto.semos_transfers.confirm_required")) unless params[:confirm] == "1"

      recipient = @recipients.find { _1.id == @recipient_id }
      entry = Semos::Transfer.transfer!(from: current_member, to: recipient, amount: @amount, memo: @memo)
      redirect_to my_semisto_semos_path, notice: t("my_semisto.semos_transfers.sent", amount: Semos.amount(entry.amount_cents), name: recipient.name)
    rescue Semos::Ledger::Error => e
      refuse(e.message.upcase_first)
    end

    private

    def load_context
      @wallet = SemosAccount.wallet_of(current_member)
      return unless @wallet
      @recipients = Semos::Transfer.recipients_for(current_member).to_a
      @balance_cents = @wallet.balance_cents
      @spendable_cents = [ @balance_cents - @wallet.floor_cents.to_i, 0 ].max
    end

    def refuse(message)
      flash.now[:alert] = message
      render :new, status: :unprocessable_content
    end
  end
end
