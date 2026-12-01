module Semos
  # L'HISTORIQUE RECONNU (epic #826 phase 8, D28, D35, D40, P10, P16, ISC-1608).
  #
  #   Semos::History.run!(on: Date.current)   # le crédit mensuel de l'historique, pour tous les hubs
  #   Semos::History.plan_for(wallet)         # où en est l'historique d'un membre, et son prochain crédit
  #   Semos::History.new(hub).people          # ce que chacun a donné avant l'ouverture (pilotage)
  #
  # Les heures données AVANT l'ouverture des Semos ne sont pas oubliées : une
  # heure pointée en « Semos » (`billable = false`, D37) avant la date de
  # coupure vaut 1 Semos, comme après — mais elle est créditée petit à petit,
  # sur `history_spread_months` mois (10 ans ratifiés, D28), pour que
  # l'historique ne noie pas la monnaie le premier mois (P10).
  #
  # UNE SEULE DATE DE COUPURE (D35, P16) : la veille de l'ouverture des Semos du
  # hub (sa toute première règle). Ce qui est daté d'avant est de l'historique ;
  # ce qui est daté du jour d'ouverture ou d'après est crédité la nuit par
  # `Semos::Emission`, qui lit la même date. Aucune heure ne passe deux fois,
  # aucune ne tombe entre les deux.
  #
  # UN CRÉDIT PAR MOIS, À RATTRAPAGE. Le premier mois est celui qui suit
  # l'ouverture. Le mois k (1 ≤ k ≤ étalement), un membre doit avoir reçu en
  # tout k/étalement de son historique ; le crédit du mois est l'écart entre ce
  # dû cumulé et ce qu'il a déjà reçu. Ce calcul tient tout seul les cas qui
  # comptent :
  #   - le dernier import des timesheets Notion (D40) ajoute des heures d'avant
  #     la coupure : le mois suivant rattrape la part des mois déjà passés ;
  #   - un membre qui active son portefeuille en cours de route reçoit, la nuit
  #     qui suit, tous les mois écoulés (comme l'émission, qui crédite les
  #     heures d'avant l'activation) ;
  #   - une heure d'historique retirée du pointage fait baisser le dû : rien
  #     n'est repris (jamais de clawback, D7), les crédits suivants attendent
  #     que le dû ait rattrapé ce qui a été donné.
  # Au bout de l'étalement, le membre a reçu exactement son historique.
  #
  # UNE FOIS PAR MOIS, JAMAIS DEUX : le job passe chaque nuit, avant la fonte ;
  # un portefeuille qui porte déjà un crédit d'historique daté de ce mois est
  # sauté — même contre-passé, une correction humaine n'est pas défaite par la
  # nuit d'après. Les crédits du 1er sont datés du 1er : ils ne fondent pas ce
  # mois-ci (D14).
  #
  # Ce qui compte : les heures « Semos », actives, sur un projet du hub du
  # portefeuille, pointées par le compte Terranova du membre — exactement le
  # périmètre de l'émission nocturne. Seul un portefeuille actif reçoit ; un
  # portefeuille gelé rattrape à son dégel.
  class History
    Result = Data.define(:granted, :failed) do
      def self.empty = new(granted: 0, failed: 0)
      def self.one(field) = empty.with(field => 1)
      def +(other) = Result.new(granted: granted + other.granted, failed: failed + other.failed)
    end

    # L'historique d'un membre : ce qu'il a donné, ce qu'il a reçu, et la suite.
    Plan = Data.define(:cutoff_on, :hours_cents, :granted_cents, :spread_months, :months_elapsed, :next_on, :next_cents) do
      def total_cents = hours_cents
      def left_cents = [ hours_cents - granted_cents, 0 ].max
      def monthly_cents = (hours_cents.to_d / spread_months).round.to_i
      def months_left = [ spread_months - months_elapsed, 0 ].max
    end

    # Une personne qui a donné des heures avant l'ouverture (pilotage).
    Person = Data.define(:user, :member, :wallet, :hours_cents, :granted_cents)

    # Les totaux du hub, pour le tableau de bord de pilotage (D13 : des totaux,
    # jamais un solde individuel).
    Summary = Data.define(:cutoff_on, :first_month, :spread_months, :hours_cents, :people, :with_wallet, :granted_cents) do
      def left_cents = [ hours_cents - granted_cents, 0 ].max
      def monthly_cents = (hours_cents.to_d / spread_months).round.to_i
    end

    LOCK_KEY = 0x5E309

    class << self
      def run!(on: Date.current)
        SemosPolicy.distinct.pluck(:hub_id).sum(Result.empty) do |hub_id|
          new(Hub.find(hub_id), on: on).run!
        end
      end

      def plan_for(wallet, on: Date.current)
        return nil unless wallet
        new(wallet.hub, on: on).plan_for(wallet)
      end
    end

    attr_reader :hub, :on

    def initialize(hub, on: Date.current)
      @hub = hub
      @on = on
    end

    # La date d'ouverture des Semos du hub : sa toute première règle.
    def opened_on = @opened_on ||= hub.semos_policies.minimum(:effective_from)

    # La veille de l'ouverture (D35) : la dernière date de l'historique.
    def cutoff_on = opened_on && opened_on - 1

    # Le premier mois de crédit : celui qui suit l'ouverture.
    def first_month = opened_on && opened_on.next_month.beginning_of_month

    def spread_months = policy&.history_spread_months

    def run!
      return Result.empty unless opened_on && policy && on >= first_month

      SemosEntry.transaction do
        SemosEntry.connection.execute("SELECT pg_advisory_xact_lock(#{LOCK_KEY}, #{hub.id.to_i})")
        hours = hours_by_user
        granted = granted_by_member
        done = done_this_month

        wallets.sum(Result.empty) do |wallet|
          user = wallet.member&.user
          next Result.empty unless wallet.active? && user && hours[user.id].to_i.positive?
          next Result.empty if done.include?(wallet.id)

          amount = due_cents(hours[user.id], months_elapsed(on)) - granted[wallet.member_id].to_i
          next Result.empty unless amount.positive?

          safely do
            grant!(wallet, amount, hours[user.id])
            Result.one(:granted)
          end
        end
      end
    end

    def plan_for(wallet)
      return nil unless opened_on && policy
      user = wallet.member&.user
      hours = user ? hours_by_user[user.id].to_i : 0
      return nil unless hours.positive?

      granted = granted_by_member[wallet.member_id].to_i
      elapsed = on >= first_month ? months_elapsed(on) : 0
      next_on, next_cents = next_credit(wallet, hours, granted)
      Plan.new(cutoff_on: cutoff_on, hours_cents: hours, granted_cents: granted, spread_months: spread_months,
               months_elapsed: elapsed, next_on: next_on, next_cents: next_cents)
    end

    # Toutes les personnes qui ont donné des heures avant l'ouverture, avec ce
    # qu'elles ont déjà reçu — y compris celles qui n'ont pas (encore) de
    # portefeuille : le pilotage voit ce qui reste à reconnaître.
    def people
      return [] unless opened_on
      granted = granted_by_member
      by_user = SemosAccount.wallets.open.where(hub: hub).includes(member: :user)
                            .each_with_object({}) { |w, index| index[w.member.user.id] = w if w.member&.user }
      users = User.where(id: hours_by_user.keys).includes(:member).index_by(&:id)
      hours_by_user.filter_map do |user_id, cents|
        next unless cents.positive?
        wallet = by_user[user_id]
        member = wallet&.member || users[user_id]&.member
        Person.new(user: users[user_id], member: member, wallet: wallet, hours_cents: cents,
                   granted_cents: member ? granted[member.id].to_i : 0)
      end.sort_by { |person| [ -person.hours_cents, person.user&.full_name.to_s ] }
    end

    def summary
      return nil unless opened_on && policy
      list = people
      Summary.new(cutoff_on: cutoff_on, first_month: first_month, spread_months: spread_months,
                  hours_cents: list.sum(&:hours_cents), people: list.size, with_wallet: list.count(&:wallet),
                  granted_cents: list.sum(&:granted_cents))
    end

    private

    def policy = @policy ||= SemosPolicy.in_force_on(hub, [ on, opened_on ].compact.max)

    # Le rang du mois de `date` dans l'étalement (1 pour le premier mois),
    # plafonné à l'étalement.
    def months_elapsed(date)
      months = (date.year * 12 + date.month) - (first_month.year * 12 + first_month.month) + 1
      months.clamp(0, spread_months)
    end

    # Ce qu'un membre doit avoir reçu en tout au mois k.
    def due_cents(hours_cents, months) = (hours_cents.to_d * months / spread_months).round.to_i

    # Le prochain crédit : cette nuit si le mois n'est pas encore servi (ou
    # rattrapé), sinon le 1er du mois suivant. Un portefeuille gelé n'en a pas.
    def next_credit(wallet, hours, granted)
      return [ nil, 0 ] unless wallet.active?
      date =
        if on < first_month then first_month
        elsif done_this_month.include?(wallet.id) then on.next_month.beginning_of_month
        else on + 1
        end
      amount = due_cents(hours, months_elapsed(date)) - granted
      amount.positive? ? [ date, amount ] : [ nil, 0 ]
    end

    def wallets
      @wallets ||= SemosAccount.wallets.open.where(hub: hub).includes(member: :user).order(:id).to_a
    end

    # Les heures « Semos » d'avant la coupure, en centi-Semos, par compte
    # Terranova (1 heure = 1 Semos, arrondi ligne par ligne comme l'émission).
    def hours_by_user
      @hours_by_user ||= begin
        recordings = Recording.active.where(recordable_type: "Timesheet", bucket_id: hub.projects.select(:id))
        Timesheet.where(id: recordings.select(:recordable_id), billable: false, worked_on: ..cutoff_on)
                 .where.not(user_id: nil)
                 .pluck(:user_id, :hours)
                 .each_with_object(Hash.new(0)) { |(user_id, hours), sums| sums[user_id] += (hours.to_d * 100).round.to_i }
      end
    end

    # Ce que chaque membre a déjà reçu d'historique dans ce hub (crédits non
    # contre-passés), tous ses portefeuilles confondus — un membre qui rouvre
    # un portefeuille ne reçoit pas son historique deux fois.
    def granted_by_member
      @granted_by_member ||= SemosEntry.joins(:credit_account)
                                       .where(kind: "history_grant", semos_accounts: { hub_id: hub.id })
                                       .where.missing(:reversal)
                                       .group("semos_accounts.member_id").sum(:amount_cents)
    end

    # Les portefeuilles qui portent déjà leur crédit d'historique de ce mois.
    def done_this_month
      @done_this_month ||= SemosEntry.where(kind: "history_grant", credit_account_id: wallets.map(&:id),
                                            occurred_on: on.beginning_of_month..on.end_of_month)
                                     .distinct.pluck(:credit_account_id).to_set
    end

    def grant!(wallet, amount, hours_cents)
      memo = I18n.t("semos.history.label", month: months_elapsed(on), spread: spread_months,
                    hours: Semos.amount(hours_cents), date: Semos.date(cutoff_on))
      Ledger.post!(debit: SemosAccount.system!(hub, :emission), credit: wallet, amount_cents: amount,
                   kind: "history_grant", occurred_on: on, source_label: memo, memo: memo)
    end

    def safely
      SemosEntry.transaction(requires_new: true) { yield }
    rescue Ledger::Error, ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique => e
      Rails.logger.warn("[semos:historique] hub #{hub.id} : #{e.class} — #{e.message}")
      Result.one(:failed)
    end
  end
end
