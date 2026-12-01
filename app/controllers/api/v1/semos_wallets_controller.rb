module Api
  module V1
    # API Semos (epic #826, ISC-1600) — MON portefeuille, comme « Mes Semos »
    # dans My Semisto : solde, découvert, ce qui arrive, la charte acceptée,
    # l'historique reconnu, et le relevé ligne à ligne.
    #
    # Seulement le sien (D13 : un solde n'est visible que de son titulaire),
    # et seulement dans le hub du jeton. Lecture seule : activer son
    # portefeuille, accepter la charte, envoyer des Semos ou acheter un
    # débouché sont des gestes du membre dans My Semisto, avec confirmation
    # explicite (P33) — pas des gestes de jeton.
    class SemosWalletsController < Api::V1::BaseController
      ENTRIES_LIMIT = 200

      before_action :load_wallet

      def show
        render json: { semos_wallet: @wallet && wallet_json(@wallet), semos_open: SemosPolicy.current_for(current_hub).present? }
      end

      def entries
        return render_error("no_wallet", :not_found) unless @wallet
        limit = params[:limit].to_i.clamp(1, ENTRIES_LIMIT)
        limit = 50 if params[:limit].blank?
        offset = [ params[:offset].to_i, 0 ].max
        lines = ::Semos::Wallet.statement(@wallet)
        render json: { semos_entries: lines.drop(offset).first(limit).map { line_json(_1) }, total: lines.size,
                       limit: limit, offset: offset }
      end

      private

      def load_wallet
        member = Current.user.member
        wallet = member && SemosAccount.wallet_of(member)
        @wallet = wallet if wallet&.hub_id == current_hub.id
      end

      def wallet_json(wallet)
        balance = wallet.balance_cents
        floor = wallet.floor_cents
        demurrage = ::Semos::MonthEnd.next_demurrage(wallet)
        history = ::Semos::History.plan_for(wallet)
        acceptance = SemosCharterAcceptance.latest_for(wallet.member)
        { id: wallet.id, status: wallet.status, activated_at: wallet.activated_at,
          balance_cents: balance, floor_cents: floor, spendable_cents: wallet.active? ? balance - floor : 0,
          pending_hours_cents: ::Semos::Emission.pending_for(wallet),
          held_hours_cents: ::Semos::Emission.held_for(wallet),
          pending_client_share_cents: ::Semos::InvoiceShares.pending_for(wallet),
          next_demurrage: demurrage && { on: demurrage.on, amount_cents: demurrage.amount_cents },
          history: history && { cutoff_on: history.cutoff_on, hours_cents: history.hours_cents,
                                granted_cents: history.granted_cents, spread_months: history.spread_months,
                                months_elapsed: history.months_elapsed, next_on: history.next_on,
                                next_cents: history.next_cents },
          charter: { accepted_version: acceptance&.version, accepted_at: acceptance&.accepted_at,
                     current_version: SemosCharter::VERSION,
                     needs_acceptance: !SemosCharterAcceptance.current_for?(wallet.member) } }
      end

      def line_json(line)
        entry = line.entry
        { id: entry.id, sequence: entry.sequence, occurred_on: entry.occurred_on, kind: entry.kind,
          label: line.label, detail: line.detail, amount_cents: line.amount_cents,
          balance_after_cents: line.balance_cents, reversed_entry_id: entry.reversed_entry_id }
      end
    end
  end
end
