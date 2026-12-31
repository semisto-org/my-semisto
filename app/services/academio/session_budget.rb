module Academio
  # THE BUDGET OF AN ACADEMY SESSION (2026-12-24, Michael): what we expect to
  # spend, what is spent, and where the session will land.
  #
  # ONE LIST OF PLANNED COSTS. They are the lines of the price calculator
  # (`PriceEstimate`, `projects.price_estimate`): the price asked and the budget
  # rest on the same costs, never typed twice.
  #
  # REAL REPLACES PLANNED. A real expense (Administratif) may point at the line it
  # pays (`ExpenseAllocation#budget_line_id`). For each line:
  #   remaining = 0 when settled, else max(planned - real, 0)
  #   final     = real + remaining
  # so an expense is never counted twice. A real expense that points at no line
  # was not planned: it adds up.
  #
  # NOTHING HERE TOUCHES THE BOOKS: a planned cost is neither an expense, nor
  # VAT, nor part of the closed report (`ActivityFinancialReport`).
  #
  # Every amount is EXCLUDING VAT, like the net of the report.
  class SessionBudget
    # `kind`: line (a planned cost), planned_expense (an expense announced from
    # Finances, status `planned`), expense (a real one nobody planned).
    Row = Struct.new(:kind, :id, :line, :label, :detail, :planned_cents, :real_cents, :remaining_cents,
                     :state, :due_on, :expenses, keyword_init: true) do
      def final_cents = real_cents + remaining_cents
    end

    # The budget at a number of participants: today's, or the target.
    Scenario = Struct.new(:key, :count, :revenue_cents, :revenue_detail, :rows, keyword_init: true) do
      def planned_cents = rows.sum(&:planned_cents)
      def real_cents = rows.sum(&:real_cents)
      def remaining_cents = rows.sum(&:remaining_cents)
      def final_cents = rows.sum(&:final_cents)
      def result_cents = revenue_cents - final_cents
    end

    # Beyond that, the price will never cover the costs in practice.
    MAX_BREAK_EVEN = 500

    attr_reader :activity

    # `except_expense`: the expense being edited in Administratif, whose own share
    # must not count when the form offers the lines still open.
    def initialize(activity, except_expense: nil)
      @activity = activity
      @except_expense = except_expense
    end

    def report = @report ||= ActivityFinancialReport.for(activity)
    def estimate = @estimate ||= activity.price_estimate_view

    def enrolled_count
      @enrolled_count ||= Recording.active.where(recordable_type: "Participant", bucket_id: activity.id)
                                   .joins("JOIN participants p ON p.id = recordings.recordable_id")
                                   .where(p: { status: ExpectedRevenue::ENROLLED_STATUSES }).count
    end

    def target_count = estimate.participants

    # Today, then the target when there are places left to fill to reach it.
    def scenarios
      @scenarios ||= [ scenario(:current, enrolled_count),
                       (scenario(:target, target_count) if target_count.to_i > enrolled_count) ].compact
    end

    def current = scenarios.first

    # What the screen opens on: nobody registered yet, the target says more.
    def default_scenario = enrolled_count.zero? ? scenarios.last : current

    def real_expenses_count = allocations.map(&:expense_id).uniq.size
    def planned? = lines.any? || planned_allocations.any?

    # The price of one place, VAT included: the base tariff, else the price the
    # calculator gives.
    def unit_price_incl_vat_cents
      @unit_price_incl_vat_cents ||= [ activity.base_tariff&.price_cents.to_i, estimate.selected_price_incl_vat_cents.to_i ].find(&:positive?).to_i
    end

    # How many registrations at full price cover the costs (nil: none does).
    def break_even_count
      return @break_even_count if defined?(@break_even_count)

      unit = report.excl_vat(unit_price_incl_vat_cents)
      other = report.other_revenue_excl_vat_cents
      @break_even_count = (0..MAX_BREAK_EVEN).find { |n| other + n * unit >= rows(n).sum(&:final_cents) } if unit.positive?
    end

    # The planned lines still open, for the Administratif form (`keep`: those the
    # expense being edited already points at).
    def open_lines(keep: nil)
      rows(default_scenario.count).select { |r| r.kind == :line && (r.remaining_cents.positive? || Array(keep).include?(r.id)) }
    end

    # Planned costs with a date and something left to pay, for the treasury.
    def dated_remaining = rows(default_scenario.count).select { |r| r.kind == :line && r.due_on && r.remaining_cents.positive? }

    # The lines that carry an amount; the calculator's empty presets do not count.
    def lines
      @lines ||= estimate.lines.select { |l| l.total_cents.positive? || by_line.key?(l.id) }
    end

    private

    # ── Receipts ──────────────────────────────────────────────────────────────
    # What the registrations commit to, or what was already paid when it is more
    # (someone who withdrew after paying), then the places still to fill.
    def scenario(key, count)
      committed = [ report.expected_cents, report.registrations_cents ].max
      to_fill = [ count - enrolled_count, 0 ].max
      incl = committed + to_fill * unit_price_incl_vat_cents
      Scenario.new(key: key, count: count, revenue_cents: report.excl_vat(incl) + report.other_revenue_excl_vat_cents,
                   revenue_detail: revenue_detail(count, incl), rows: rows(count))
    end

    def revenue_detail(count, incl)
      parts = []
      if count.positive? && incl == count * unit_price_incl_vat_cents
        parts << I18n.t("session_budget.revenue.places", count: count, price: eur(unit_price_incl_vat_cents))
      elsif incl.positive?
        parts << I18n.t("session_budget.revenue.incl_vat", amount: eur(incl))
      end
      other = report.other_revenue_excl_vat_cents
      parts << I18n.t("session_budget.revenue.other", amount: eur(other)) if other.positive?
      parts.join(" · ").presence || I18n.t("session_budget.revenue.none")
    end

    # ── Costs ─────────────────────────────────────────────────────────────────
    def rows(count) = lines.map { |l| line_row(l, count) } + planned_rows + unplanned_rows

    def line_row(line, count)
      shares = by_line[line.id] || []
      planned = line.per_participant? ? line.total_cents * count : line.total_cents
      real = shares.sum(&:amount_cents)
      settled = shares.any?(&:budget_line_settled?)
      remaining = settled ? 0 : [ planned - real, 0 ].max
      state = if shares.empty? then "upcoming"
      elsif remaining.positive? then "partial"
      else "done"
      end
      Row.new(kind: :line, id: line.id, line: line, label: line.label, detail: line_detail(line, count, state, real - planned),
              planned_cents: planned, real_cents: real, remaining_cents: remaining, state: state, due_on: line.due_on,
              expenses: shares.map(&:expense))
    end

    def line_detail(line, count, state, gap)
      return I18n.t("session_budget.detail.#{gap.positive? ? 'over' : 'under'}", amount: eur(gap.abs)) if state == "done" && gap.nonzero?
      return I18n.t("session_budget.detail.as_planned") if state == "done"

      unit = eur(line.unit_cents)
      quantity = line.quantity.frac.zero? ? line.quantity.to_i.to_s : line.quantity.to_s("F").tr(".", ",")
      if line.per_participant?
        return I18n.t("session_budget.detail.per_participant", price: eur(line.total_cents), count: count)
      end
      if line.quantity != 1
        units = I18n.t("session_budget.units.#{line.kind}", count: line.quantity.to_f, default: "")
        return [ [ quantity, units.presence ].compact.join(" "), unit ].join(" × ")
      end
      return line.supplier if line.supplier.present?

      I18n.t("session_budget.detail.added_on", date: day(line.added_on)) if line.added_on
    end

    # Announced from Finances (« Signaler une dépense prévue ») on this session.
    def planned_rows
      @planned_rows ||= planned_allocations.map do |a|
        ex = a.expense
        Row.new(kind: :planned_expense, id: a.id, label: ex.name, detail: I18n.t("session_budget.detail.announced"),
                planned_cents: a.amount_cents, real_cents: 0, remaining_cents: a.amount_cents, state: "upcoming",
                due_on: ex.payment_date || ex.invoice_date, expenses: [])
      end
    end

    def unplanned_rows
      @unplanned_rows ||= (by_line[nil] || []).map do |a|
        ex = a.expense
        # Without any forecast, nothing was « not planned »: a past session only
        # lists what it spent.
        Row.new(kind: :expense, id: a.id, label: ex.name,
                detail: planned? ? I18n.t("session_budget.detail.unplanned") : (day(ex.invoice_date) if ex.invoice_date),
                planned_cents: 0, real_cents: a.amount_cents, remaining_cents: 0,
                state: planned? ? "unplanned" : "done", expenses: [ ex ])
      end
    end

    # Real shares by line id; nil gathers those that point at no known line (a
    # line removed since makes its expenses unplanned, never invisible).
    def by_line
      @by_line ||= begin
        known = estimate.lines.map(&:id)
        allocations.group_by { |a| a.budget_line_id if known.include?(a.budget_line_id) }
      end
    end

    def allocations
      @allocations ||= begin
        scope = ActivityFinancialReport.expense_allocations(activity.hub, activity.id).preload(:expense)
        scope = scope.where.not(expense_id: @except_expense.id) if @except_expense&.persisted?
        scope.order(Arel.sql("expenses.invoice_date ASC NULLS LAST, expenses.id ASC")).to_a
      end
    end

    # An announced expense that points at a line is that line's own forecast: it
    # is already there.
    def planned_allocations
      @planned_allocations ||= ExpenseAllocation.joins(:expense).preload(:expense)
                                                .where(expenses: { hub_id: activity.hub_id, status: "planned" }, project_id: activity.id)
                                                .reject { |a| estimate.lines.any? { |l| l.id == a.budget_line_id } }
    end

    # « 30 € », « 0,47 € »: no useless decimals, as on the screen.
    def eur(cents) = ApplicationController.helpers.eur_cents(cents).sub(/,00(?=\D*\z)/, "")
    def day(date) = I18n.l(date, format: I18n.t("session_budget.day_format"))
  end
end
