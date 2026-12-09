module MySemisto
  # Semos (epic #826 phase 3, ISC-212, ISC-1601) — « Mes Semos » dans My Semisto.
  #   show     → le portefeuille : solde, découvert, historique ; ou, s'il n'est
  #              pas encore ouvert, la charte à accepter pour l'activer.
  #   charter  → relire la charte, et la version qu'on a acceptée.
  #   activate → activer son portefeuille = accepter la charte (article 12).
  #   accept   → accepter une nouvelle version de la charte.
  #
  # Accepter la charte est un geste personnel : un admin qui ouvre le portail
  # d'un membre (prise d'identité) voit tout, mais ne peut ni activer ni accepter
  # à sa place.
  class SemosController < BaseController
    before_action :require_asbl_member!
    before_action :load_context
    before_action :refuse_impersonation!, only: %i[activate accept]

    def show
      return if redirige_vers_react

      return unless @wallet
      @balance_cents = @wallet.balance_cents
      @floor_cents = @wallet.floor_cents
      @lines = Semos::Wallet.statement(@wallet)
      @pending_cents = Semos::Emission.pending_for(@wallet)
      @held_cents = Semos::Emission.held_for(@wallet)
      @pending_client_share_cents = Semos::InvoiceShares.pending_for(@wallet)
      @next_demurrage = Semos::MonthEnd.next_demurrage(@wallet)
      @history = Semos::History.plan_for(@wallet)
      @needs_acceptance = Semos::Wallet.needs_acceptance?(current_member)
    end

    def charter
      return redirect_to(my_semisto_semos_path) unless @charter
      return if redirige_vers_react
      @acceptance = SemosCharterAcceptance.latest_for(current_member)
    end

    def activate
      Semos::Wallet.activate!(current_member, accepted_version: params[:charter_version])
      redirect_to my_semisto_semos_path, notice: t("my_semisto.semos.activated")
    rescue Semos::Ledger::Refused => e
      redirect_to my_semisto_semos_path, alert: e.message.upcase_first
    end

    def accept
      Semos::Wallet.accept_charter!(current_member, accepted_version: params[:charter_version])
      redirect_to my_semisto_semos_path, notice: t("my_semisto.semos.accepted")
    rescue Semos::Ledger::Refused => e
      redirect_to my_semisto_semos_path, alert: e.message.upcase_first
    end

    private

    def load_context
      @wallet = SemosAccount.wallet_of(current_member)
      @hub = Semos::Wallet.hub_for(current_member)
      @policy = @hub && SemosPolicy.current_for(@hub)
      @charter = SemosCharter.new(@policy) if @policy
    end

    def refuse_impersonation!
      return unless impersonating?
      redirect_to my_semisto_semos_path, alert: t("my_semisto.semos.impersonation_refused")
    end
  end
end
