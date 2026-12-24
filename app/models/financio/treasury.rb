# ISC-1516 → ISC-1523 — LA TRÉSORERIE : ce qu'on a, ce qui va entrer et
# sortir, et ce que ça donne dans trois mois.
#
# Tout ici est en TTC et en MOUVEMENTS : c'est l'argent qui bouge sur les
# comptes, pas le résultat comptable (qui vit en HT dans `Financio::Ledger`).
#
# LA PROJECTION EST UNE ESTIMATION, et elle le dit. Ses hypothèses sont
# écrites à l'écran, poste par poste, parce qu'un chiffre de projection dont on
# ne voit pas la fabrication est un chiffre qu'on croit ou qu'on rejette en
# bloc — et ni l'un ni l'autre n'aide à décider.
#
#   solde de fin = solde de début
#                + factures émises non encaissées, à leur échéance
#                + recettes habituelles (moyenne mensuelle des 12 mois pleins)
#                − factures reçues non payées, à leur échéance
#                − dépenses prévues (statut `planned`, budgets des sessions), à leur date
#                − charges courantes (moyenne mensuelle des 6 mois pleins)
#
# Les moyennes sont ANCRÉES sur le dernier mouvement bancaire, pas sur
# aujourd'hui : si les relevés s'arrêtent en juillet, une moyenne calculée
# jusqu'en septembre compterait deux mois vides et ferait croire à des charges
# qui s'effondrent. Tout ce qui est dû d'ici la fin du mois courant — retards
# compris — tombe dans le premier mois projeté.
module Financio
  class Treasury
    PROJECTION_MONTHS = 3
    HISTORY_MONTHS = 12
    OUTFLOW_WINDOW = 6
    INFLOW_WINDOW = 12
    DEFAULT_PAYMENT_DAYS = 30

    Account = Struct.new(:account, :balance_cents, :last_movement_on, keyword_init: true)
    Point = Struct.new(:month, :balance_cents, :projected, keyword_init: true)
    Month = Struct.new(:month, :start_cents, :receivables_cents, :habitual_cents, :payables_cents,
                       :planned_cents, :running_cents, :end_cents, keyword_init: true)
    Item = Struct.new(:document, :amount_cents, :due_on, :days_late, keyword_init: true)
    # Un coût prévu au budget d'une session Academy : pas une pièce, il n'en a que
    # ce que l'écran lit. Il se retire dans le budget de la session, pas d'ici.
    BudgetCost = Struct.new(:id, :name, :supplier, :requested_by, :requested_by_id, :status, keyword_init: true)
    # Passé ce délai, un coût prévu dont la facture n'est jamais arrivée ne pèse
    # plus sur les mois à venir.
    BUDGET_GRACE = 60.days

    attr_reader :scope

    def initialize(scope, freshness: Freshness.new(scope))
      @scope = scope
      @freshness = freshness
    end

    def today = scope.today

    # ── Aujourd'hui ────────────────────────────────────────────────────────

    def available_cents = @available_cents ||= scope.transactions.sum(:amount_cents)

    def accounts
      @accounts ||= begin
        balances = scope.transactions.group(:cash_account_id).sum(:amount_cents)
        last_dates = scope.transactions.group(:cash_account_id).maximum(:date)
        scope.cash_accounts.includes(:structure).ordered.map do |account|
          Account.new(account: account, balance_cents: balances[account.id].to_i, last_movement_on: last_dates[account.id])
        end
      end
    end

    # ── Les moyennes ───────────────────────────────────────────────────────

    def anchor_month = (@freshness.last_bank_movement_on || today).beginning_of_month

    def monthly_outflow_cents
      @monthly_outflow_cents ||= average_flow(:debits, OUTFLOW_WINDOW)
    end

    def monthly_inflow_cents
      @monthly_inflow_cents ||= average_flow(:credits, INFLOW_WINDOW)
    end

    # ── Le seuil et l'autonomie ────────────────────────────────────────────

    def safety_months = Settings.safety_months(scope.hub)

    def safety_threshold_cents
      return nil unless monthly_outflow_cents&.positive?
      (monthly_outflow_cents * safety_months).round
    end

    def autonomy_months
      return nil unless monthly_outflow_cents&.positive?
      available_cents.to_f / monthly_outflow_cents
    end

    # ISC-1516 — trois états. « À surveiller » dès que la projection passe
    # sous le seuil, même si aujourd'hui est confortable : c'est précisément
    # ce qu'on veut voir venir.
    def verdict
      return :unknown if autonomy_months.nil?
      return :tight if autonomy_months < safety_months
      return :watch if autonomy_months < safety_months + 1
      return :watch if lowest_projected && lowest_projected.end_cents < safety_threshold_cents
      :ok
    end

    # ── L'historique ───────────────────────────────────────────────────────

    # ISC-1518 — un solde de fin de mois par mois, reconstruit depuis les
    # mouvements : Σ de tout ce qui a eu lieu jusqu'au dernier jour du mois. Le
    # dernier point est le solde du jour.
    def history
      @history ||= begin
        first = today.beginning_of_month << (HISTORY_MONTHS - 1)
        before = scope.transactions.where(date: ...first).sum(:amount_cents)
        by_month = scope.transactions.where(date: first..today)
                        .group(Arel.sql("date_trunc('month', transactions.date)::date")).sum(:amount_cents)
        running = before
        (0...HISTORY_MONTHS).map do |i|
          month = first >> i
          running += by_month[month].to_i
          Point.new(month: month, balance_cents: running, projected: false)
        end
      end
    end

    # ── La projection ──────────────────────────────────────────────────────

    def projection
      @projection ||= begin
        start = available_cents
        receivables_by = bucket(receivables)
        payables_by = bucket(payables)
        planned_by = bucket(planned)
        (1..PROJECTION_MONTHS).map do |i|
          month = today.beginning_of_month >> i
          row = Month.new(
            month: month,
            start_cents: start,
            receivables_cents: receivables_by[i].to_i,
            habitual_cents: monthly_inflow_cents.to_i,
            payables_cents: payables_by[i].to_i,
            planned_cents: planned_by[i].to_i,
            running_cents: monthly_outflow_cents.to_i
          )
          row.end_cents = start + row.receivables_cents + row.habitual_cents - row.payables_cents - row.planned_cents - row.running_cents
          start = row.end_cents
          row
        end
      end
    end

    def lowest_projected = projection.min_by(&:end_cents)

    # ISC-1518 — la courbe : 12 mois réels puis 3 projetés.
    def series
      history + projection.map { |m| Point.new(month: m.month, balance_cents: m.end_cents, projected: true) }
    end

    # ── Les encours ────────────────────────────────────────────────────────

    # ISC-1523 — ce qu'on nous doit : recettes confirmées pas encore
    # encaissées. Une recette n'a pas de date d'échéance propre ; on la déduit
    # du délai de paiement du hub (celui des CGV des devis, 30 jours).
    def receivables
      @receivables ||= scope.all_revenues.where(status: "confirmed").includes(:contact).map do |revenue|
        issued = revenue.date || revenue.created_at.to_date
        due = issued + payment_days
        Item.new(document: revenue, amount_cents: revenue.total_incl_vat_cents.to_i, due_on: due, days_late: [ (today - due).to_i, 0 ].max)
      end.sort_by { -_1.amount_cents }
    end

    # Ce qu'on doit : dépenses reçues, pas encore payées.
    def payables
      @payables ||= scope.all_expenses.where(status: %w[processing ready_for_payment]).map do |expense|
        issued = expense.invoice_date || expense.created_at.to_date
        due = expense.payment_date || (issued + DEFAULT_PAYMENT_DAYS)
        Item.new(document: expense, amount_cents: expense.total_incl_vat_cents.to_i, due_on: due, days_late: [ (today - due).to_i, 0 ].max)
      end.sort_by { -_1.amount_cents }
    end

    # ISC-1546 — les dépenses prévues, y compris celles signalées depuis la
    # lentille. Leur date est la date de paiement prévue, à défaut la date de
    # facture, à défaut le jour où on les a signalées.
    def planned
      @planned ||= scope.planned_expenses.map do |expense|
        due = expense.payment_date || expense.invoice_date || expense.created_at.to_date
        amount = expense.total_incl_vat_cents.to_i.nonzero? || expense.amount_excl_vat_cents.to_i
        Item.new(document: expense, amount_cents: amount, due_on: due, days_late: 0)
      end.concat(session_budget_costs).sort_by(&:due_on)
    end

    # 2026-12-24 — les coûts datés du budget des sessions Academy, pour ce qui
    # reste à venir, hors TVA (celle d'une facture pas encore reçue est inconnue).
    # Une session n'a pas de structure : ses coûts comptent dans celle par défaut,
    # comme une dépense saisie sans en choisir. Une session close ou annulée ne
    # prévoit plus rien.
    def session_budget_costs
      return [] if scope.structure && scope.structure != Structure.default_for(scope.hub)

      sessions = scope.hub.projects.active.where(kind: "academy", is_template: false)
                      .where("projects.price_estimate::text LIKE ?", "%\"due_on\"%")
                      .where.not(id: ContributionClosing.select(:project_id)).reject(&:academy_cancelled?)
      sessions.flat_map do |session|
        Academio::SessionBudget.new(session).dated_remaining.filter_map do |row|
          next if row.due_on < today - BUDGET_GRACE

          name = I18n.t("session_budget.treasury_name", label: row.label, session: session.name)
          cost = BudgetCost.new(id: "budget-#{session.id}-#{row.id}", name: name, supplier: row.line.supplier, status: "budget")
          Item.new(document: cost, amount_cents: row.remaining_cents, due_on: row.due_on, days_late: 0)
        end
      end
    end

    # « D'où vient ce chiffre ? » (CA du 2026-10-26) — le détail d'une case de
    # la projection : les pièces qui tombent ce mois-là (1 = le mois prochain,
    # retards compris), et les mois qui font une moyenne.
    def items_in_month(kind, index)
      public_send(kind).select { bucket_index(_1.due_on) == index }
    end

    # Les totaux mois par mois de la fenêtre d'une moyenne : ce que
    # `monthly_inflow_cents` (:credits) ou `monthly_outflow_cents` (:debits)
    # divise par le nombre de mois. Les mois sans mouvement valent zéro, et
    # comptent : c'est aussi ce que fait la moyenne.
    def flow_months(kind)
      months = kind == :debits ? OUTFLOW_WINDOW : INFLOW_WINDOW
      first = anchor_month << months
      movements = scope.real_transactions.where(date: first..(anchor_month - 1)).public_send(kind)
      totals = movements.group(Arel.sql("date_trunc('month', transactions.date)::date")).sum(:amount_cents)
      (0...months).map { |i| m = first >> i; [ m, totals[m].to_i.abs ] }
    end

    def receivables_cents = receivables.sum(&:amount_cents)
    def payables_cents = payables.sum(&:amount_cents)
    def late_receivables(days = 60) = receivables.select { _1.days_late > days }

    private

    def payment_days = ConceptioSettings.payment_days(scope.hub).presence || DEFAULT_PAYMENT_DAYS

    # Moyenne mensuelle des crédits (ou des débits) réels sur N mois PLEINS
    # précédant le mois du dernier mouvement bancaire. nil sans aucune donnée.
    def average_flow(kind, months)
      window = (anchor_month << months)..(anchor_month - 1)
      movements = scope.real_transactions.where(date: window)
      return nil unless movements.exists?
      total = kind == :debits ? -movements.debits.sum(:amount_cents) : movements.credits.sum(:amount_cents)
      (total.to_f / months).round
    end

    # Range les échéances par mois projeté : 1 = le mois qui suit le mois
    # courant. Ce qui est dû avant (retards compris) tombe dans le premier.
    def bucket(items)
      items.each_with_object(Hash.new(0)) do |item, acc|
        index = bucket_index(item.due_on)
        acc[index] += item.amount_cents if index <= PROJECTION_MONTHS
      end
    end

    def bucket_index(date)
      base = today.beginning_of_month
      [ (date.year * 12 + date.month) - (base.year * 12 + base.month), 1 ].max
    end
  end
end
