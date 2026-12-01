# ISC-1606 (epic #826 phase 6, D39, D13, D27) — « Les Semos » dans la lentille
# Finances : le tableau de bord du groupe de pilotage, en lecture seule.
#
# Ce qu'il montre, tout calculé depuis le registre (rien n'est stocké) : la
# masse en circulation, le pot commun, les portefeuilles au plancher, la chaîne
# vérifiée, et mois par mois les Semos créés (par canal), fondus et absorbés
# (par pôle), avec le ratio absorbés/créés — l'indicateur n°1 du pilotage
# (objectif : au-dessus de 0,8).
#
# CE QU'IL NE MONTRE PAS : un solde individuel. La transparence décidée (D13,
# D30) est « chacun son compte + totaux collectifs » ; ici, que des totaux.
#
# Une contre-passation compte en négatif dans la colonne de l'écriture qu'elle
# annule : une heure créditée puis retirée ne compte pas comme créée. Les Semos
# n'ont pas de structure : le tableau porte sur tout le hub.
module Financio
  class SemosBoard
    CREATION_KINDS = %w[volunteer_grant initial_grant client_share invoice_fee history_grant].freeze
    TARGET_RATIO = 0.8
    MONTHS = 12

    Month = Data.define(:month, :created_by_kind, :exchanged_cents, :melted_cents, :absorbed_by_pole, :honored_cents) do
      def created_cents = created_by_kind.values.sum
      def absorbed_cents = absorbed_by_pole.values.sum
      def ratio = created_cents.positive? ? absorbed_cents.to_f / created_cents : nil
    end

    attr_reader :hub, :today

    def initialize(hub, today: Date.current)
      @hub = hub
      @today = today
    end

    def open? = opened_on.present?

    def opened_on = @opened_on ||= hub.semos_policies.minimum(:effective_from)&.then { _1 <= today ? _1 : nil }
    def policy = @policy ||= SemosPolicy.current_for(hub)

    def accounts = @accounts ||= SemosAccount.where(hub_id: hub.id).includes(:pole).to_a
    def wallets = accounts.select(&:member_wallet?)

    def balances
      @balances ||= begin
        ids = accounts.map(&:id)
        credits = SemosEntry.where(credit_account_id: ids).group(:credit_account_id).sum(:amount_cents)
        debits = SemosEntry.where(debit_account_id: ids).group(:debit_account_id).sum(:amount_cents)
        ids.index_with { credits[_1].to_i - debits[_1].to_i }
      end
    end

    def circulation_cents = wallets.sum { balances[_1.id] }
    def active_wallets = wallets.count(&:active?)
    def pot_cents = accounts.find { _1.kind == "community_pot" }&.then { balances[_1.id] }.to_i

    # Les portefeuilles arrivés au plancher : ils ne peuvent plus dépenser.
    def at_floor
      return 0 unless policy
      wallets.reject(&:closed?).count { balances[_1.id] <= policy.member_floor_cents }
    end

    def chain = @chain ||= ::Semos::Ledger.verify_chain

    # L'historique reconnu (D28, D35) : les heures d'avant l'ouverture, en totaux.
    def history = open? ? (@history ||= ::Semos::History.new(hub, on: today).summary) : nil

    # Les mois depuis l'ouverture (au plus les douze derniers), du plus récent
    # au plus ancien.
    def months
      return [] unless open?
      first = [ opened_on.beginning_of_month, (today << (MONTHS - 1)).beginning_of_month ].max
      count = (today.year * 12 + today.month) - (first.year * 12 + first.month) + 1
      (0...count).map do |i|
        month = first >> i
        rows = flows.select { _1[:month] == month }
        sum = ->(kind) { rows.select { _1[:kind] == kind }.sum { _1[:cents] } }
        Month.new(
          month: month,
          created_by_kind: CREATION_KINDS.index_with { sum.(_1) },
          exchanged_cents: sum.("transfer"),
          melted_cents: sum.("demurrage"),
          absorbed_by_pole: rows.select { _1[:kind] == "purchase" }.group_by { pole_for(_1[:account_id]) }
                                .transform_values { |list| list.sum { _1[:cents] } },
          honored_cents: sum.("pole_burn")
        )
      end.reverse
    end

    def totals
      list = months
      created = list.sum(&:created_cents)
      absorbed = list.sum(&:absorbed_cents)
      { created: created, exchanged: list.sum(&:exchanged_cents), melted: list.sum(&:melted_cents), absorbed: absorbed,
        ratio: created.positive? ? absorbed.to_f / created : nil }
    end

    # Ce que le contrôle nocturne a retenu et qui attend la relecture du groupe
    # de pilotage (ISC-1610), puis les dernières décisions. Une rupture de la
    # chaîne n'y est pas : la ligne « Registre vérifié » la dit déjà, et elle
    # se lève d'elle-même quand la chaîne se vérifie à nouveau.
    def flags_to_review
      @flags_to_review ||= SemosFlag.where(hub_id: hub.id).where.not(kind: "chain_broken").pending
                                    .includes(:user, timesheet: { recording: :bucket }).order(:worked_on, :id).to_a
    end

    def flags_reviewed
      @flags_reviewed ||= SemosFlag.where(hub_id: hub.id, status: %w[cleared rejected])
                                   .includes(:user, :reviewed_by, timesheet: { recording: :bucket })
                                   .order(reviewed_at: :desc).limit(10).to_a
    end

    # Les pôles qui vendent des débouchés (D21), pour la ventilation.
    def poles = months.flat_map { _1.absorbed_by_pole.keys }.uniq.compact.sort_by { [ _1.position, _1.id ] }

    private

    # Les flux nets du hub, par mois, sorte d'écriture et compte crédité. Une
    # contre-passation est rangée sous l'écriture qu'elle annule, en négatif.
    def flows
      @flows ||= begin
        ids = accounts.map(&:id)
        return [] if ids.empty?
        SemosEntry.from("semos_entries e")
                  .joins("LEFT JOIN semos_entries o ON o.id = e.reversed_entry_id")
                  .where("e.debit_account_id IN (:ids) OR e.credit_account_id IN (:ids)", ids: ids)
                  .where("e.occurred_on >= ?", opened_on.beginning_of_month)
                  .group(Arel.sql("1, 2, 3"))
                  .pluck(Arel.sql("date_trunc('month', e.occurred_on)::date"),
                         Arel.sql("COALESCE(o.kind, e.kind)"),
                         Arel.sql("COALESCE(o.credit_account_id, e.credit_account_id)"),
                         Arel.sql("SUM(CASE WHEN e.kind = 'reversal' THEN -e.amount_cents ELSE e.amount_cents END)"))
                  .map { |month, kind, account_id, cents| { month: month.to_date, kind: kind, account_id: account_id, cents: cents.to_i } }
      end
    end

    def pole_for(account_id)
      @poles_by_account ||= accounts.select(&:pole_wallet?).to_h { [ _1.id, _1.pole ] }
      @poles_by_account[account_id]
    end
  end
end
