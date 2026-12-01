module Semos
  # LA FIN DE MOIS DES SEMOS (epic #826 phase 6, D4, D14, D27, P27, P28, P58, ISC-1605).
  #
  #   Semos::MonthEnd.run!(on: Date.current)   # la fonte et la destruction du mois écoulé
  #   Semos::MonthEnd.next_demurrage(wallet)   # ce que la prochaine fonte retirerait, et quand
  #
  # Deux mouvements, une fois par mois et par compte, pour le mois qui vient de
  # se terminer :
  #
  #   1. LA FONTE (D4) : tout portefeuille de membre au solde POSITIF perd
  #      `demurrage_rate_bp` de son solde. Ce qui fond est détruit (compte
  #      `burn`) : ni Semisto ni le pot commun ne le récupèrent. Un solde nul ou
  #      négatif ne fond pas. Chaque fonte est une ligne visible dans
  #      l'historique du membre (P27).
  #   2. LES SEMOS HONORÉS (D27) : ce qu'un pôle a encaissé sur ses débouchés est
  #      détruit en entier — un pôle ne les accumule pas et ne les redépense pas.
  #
  # FIN DE MOIS DÉTERMINISTE (D14, P58) : la base est le solde constaté à minuit,
  # heure de Bruxelles, le dernier jour du mois (`balance_cents(as_of:)`, sur la
  # date de chaque écriture). Les crédits de la nuit du 1er (heures, factures)
  # sont datés du 1er : ils ne fondent pas ce mois-ci, quel que soit l'ordre des
  # jobs. Le taux est celui de la règle en vigueur ce dernier jour.
  #
  # UNE FOIS PAR MOIS, JAMAIS DEUX : le job passe chaque nuit ; un compte qui
  # porte déjà sa fonte (ou sa destruction) datée du mois suivant est sauté —
  # même si elle a été contre-passée depuis, car une correction humaine ne doit
  # pas être annulée par la nuit d'après. Une nuit manquée est rattrapée la
  # suivante. Les mois d'avant l'ouverture des Semos du hub ne fondent pas.
  class MonthEnd
    Result = Data.define(:melted, :burned, :failed) do
      def self.empty = new(melted: 0, burned: 0, failed: 0)
      def self.one(field) = empty.with(field => 1)

      def +(other)
        Result.new(melted: melted + other.melted, burned: burned + other.burned, failed: failed + other.failed)
      end
    end

    LOCK_KEY = 0x5E308

    Estimate = Data.define(:on, :amount_cents)

    class << self
      def run!(on: Date.current)
        SemosPolicy.distinct.pluck(:hub_id).sum(Result.empty) do |hub_id|
          new(Hub.find(hub_id), on: on).run!
        end
      end

      # La prochaine fonte d'un portefeuille, estimée sur son solde d'aujourd'hui.
      def next_demurrage(wallet, today: Date.current)
        policy = SemosPolicy.in_force_on(wallet.hub, today.end_of_month)
        return nil unless policy
        Estimate.new(on: today.next_month.beginning_of_month,
                     amount_cents: amount_for(wallet.balance_cents, policy.demurrage_rate_bp))
      end

      def amount_for(balance_cents, rate_bp)
        return 0 unless balance_cents.positive?
        (balance_cents.to_d * rate_bp / 10_000).round.to_i
      end
    end

    attr_reader :hub, :on

    def initialize(hub, on: Date.current)
      @hub = hub
      @on = on
    end

    # Le dernier jour du mois écoulé : la date du solde qui fond.
    def month_end = on.beginning_of_month - 1

    def run!
      opened_on = hub.semos_policies.minimum(:effective_from)
      return Result.empty unless opened_on && policy && opened_on <= month_end

      SemosEntry.transaction do
        SemosEntry.connection.execute("SELECT pg_advisory_xact_lock(#{LOCK_KEY}, #{hub.id.to_i})")
        result = Result.empty
        accounts = SemosAccount.open.where(hub: hub, kind: %w[member pole]).order(:id).to_a
        done = already_done(accounts)

        accounts.each do |account|
          next if done.include?(account.id)
          balance = account.balance_cents(as_of: month_end)
          next unless balance.positive?

          kind, amount, field =
            if account.member_wallet? then [ "demurrage", self.class.amount_for(balance, policy.demurrage_rate_bp), :melted ]
            else [ "pole_burn", balance, :burned ]
            end
          next unless amount.positive?

          result += safely do
            post!(account, amount, kind, balance)
            Result.one(field)
          end
        end
        result
      end
    end

    private

    # Les comptes dont la fin de ce mois-ci est déjà passée.
    def already_done(accounts)
      SemosEntry.where(kind: %w[demurrage pole_burn], debit_account_id: accounts.map(&:id),
                       occurred_on: (month_end + 1)..(month_end + 1).end_of_month)
                .distinct.pluck(:debit_account_id).to_set
    end

    def post!(account, amount, kind, balance)
      memo = I18n.t("semos.month_end.#{kind}", date: Semos.date(month_end, year: false), balance: Semos.amount(balance),
                    rate: Semos.percent(policy.demurrage_rate_bp))
      Ledger.post!(debit: account, credit: burn, amount_cents: amount, kind: kind,
                   occurred_on: on, source_label: memo, memo: memo)
    end

    def policy = @policy ||= SemosPolicy.in_force_on(hub, month_end)

    def burn = @burn ||= SemosAccount.system!(hub, :burn)

    def safely
      SemosEntry.transaction(requires_new: true) { yield }
    rescue Ledger::Error, ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique => e
      Rails.logger.warn("[semos:fin-de-mois] hub #{hub.id} : #{e.class} — #{e.message}")
      Result.one(:failed)
    end
  end
end
