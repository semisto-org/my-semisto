# v2 (F2) : « Trésorerie » (`/app/finances/treasury`), jumeau de l'écran v1
# `financio/treasury` (ISC-1521 → ISC-1523, ISC-1546) : les comptes et le
# total disponible, la projection des trois prochains mois case par case avec
# leur détail, l'écart au seuil de sécurité, qui nous doit et ce que nous
# devons (12 pièces, puis « et N autres »), et les dépenses déjà prévues, dont
# celles que la personne peut retirer (`mine` : elle les a signalées, et elles
# sont encore prévues, comme `Expense.planned_by`).
#
# Les montants sortent formatés et signés comme en v1 (« + 1 200,00 € »,
# « − 300,00 € », « – » pour une case vide) : l'écran ne recalcule rien.
module Financio
  class TreasuryPage < Screen
    T = "financio.treasury.show".freeze
    HOME = "financio.home.show".freeze
    LIST_LIMIT = 12
    LATE_DAYS = 60
    # La ligne, l'attribut du mois, le signe, et si elle est en gras (v1).
    ROWS = [
      [ :start, :start_cents, :plain, true ], [ :receivables, :receivables_cents, :plus, false ],
      [ :habitual, :habitual_cents, :plus, false ], [ :payables, :payables_cents, :minus, false ],
      [ :planned, :planned_cents, :minus, false ], [ :running, :running_cents, :minus, false ],
      [ :end, :end_cents, :plain, true ]
    ].freeze
    # Ces deux lignes sont des moyennes : leur détail s'ouvre même à zéro.
    ALWAYS_EXPLAINED = %i[habitual running].freeze

    def initialize(user:, **options)
      super(**options)
      @user = user
    end

    def as_json(*)
      json = { frame: frame_json, title: t("#{T}.title"), subtitle: t("#{T}.subtitle") }
      return json if scope.empty?

      json.merge(accounts: accounts_json, projection: projection_json,
                 receivables: outstanding_json(:receivables), payables: outstanding_json(:payables), planned: planned_json,
                 chart: chart_json, moves: moves_json)
    end

    private

    def treasury = @treasury ||= Financio::Treasury.new(scope, freshness: freshness)

    def chart_json
      geometry = financio_treasury_chart(treasury.series, threshold_cents: treasury.safety_threshold_cents)
      geometry.merge(title: t("financio.chart.title"), real: t("financio.chart.real"), projected: t("financio.chart.projected"),
                     threshold: (t("financio.chart.threshold", amount: eur(treasury.safety_threshold_cents)) if geometry[:threshold_y]),
                     aria: t("financio.chart.aria", now: eur(treasury.available_cents)))
    end

    def moves_json
      overview = Financio::Overview.new(scope)
      month = overview.moves_month
      { title: month ? t("#{HOME}.moves.title", month: financio_month(month, format: :long)) : t("#{HOME}.moves.title_empty"),
        items: overview.moves.map { |m| { amount: eur(m.amount_cents, signed: true), positive: m.amount_cents.positive?, label: m.label } },
        empty: t("#{HOME}.moves.empty"), more: t("#{HOME}.moves.more"), more_url: v2_url(financio_ledger_path(structure_id: structure_param)) }
    end

    def accounts_json
      total = [ treasury.available_cents, 1 ].max
      { title: t("#{T}.accounts"), total_label: t("#{T}.total"), total: eur(treasury.available_cents),
        calculation: calculation_json(calculations.available_calculation(treasury)),
        items: treasury.accounts.map do |row|
          { id: row.account.id, name: row.account.name, structure: (row.account.structure&.name if structure.nil?),
            balance: eur(row.balance_cents), negative: row.balance_cents.negative?,
            bar: (row.balance_cents.clamp(0, total) * 100.0 / total).round(1),
            last_movement: row.last_movement_on ? t("#{T}.last_movement", date: l(row.last_movement_on, format: :long)) : t("#{T}.no_movement") }
        end }
    end

    def projection_json
      months = treasury.projection
      threshold = treasury.safety_threshold_cents
      { title: t("#{T}.projection.title"), hint: t("#{T}.projection.hint"), line: t("#{T}.projection.line"),
        months: months.map { financio_month(_1.month, format: :long) },
        rows: ROWS.map { |key, attr, sign, strong| projection_row_json(months, key, attr, sign, strong) },
        threshold: threshold && {
          label: t("#{T}.projection.versus", threshold: eur(threshold)),
          cells: months.map do |m|
            gap = m.end_cents - threshold
            { below: gap.negative?, text: gap.negative? ? t("#{T}.projection.below", gap: eur(-gap)) : t("#{T}.projection.above", gap: eur(gap)) }
          end
        },
        method: t("#{T}.projection.method") }
    end

    def projection_row_json(months, key, attr, sign, strong)
      hint = t("#{T}.projection.hints.#{key}", default: "")
      { key: key.to_s, label: t("#{T}.projection.lines.#{key}"), hint: hint.presence, strong: strong,
        cells: months.each_with_index.map do |m, i|
          value = m.public_send(attr)
          empty = value.zero? && !strong
          shown = if empty then "–" elsif sign == :plus then "+ #{eur(value)}" elsif sign == :minus then "− #{eur(value)}" else eur(value) end
          tone = if strong then "strong" elsif empty then "zero" else sign.to_s end
          explained = !empty || ALWAYS_EXPLAINED.include?(key)
          { value: shown, tone: tone, calculation: (calculation_json(calculations.projection_calculation(treasury, key, m, i + 1)) if explained) }
        end }
    end

    def outstanding_json(key)
      items = treasury.public_send(key)
      { title: t("#{T}.#{key}.title"), total: eur(treasury.public_send(:"#{key}_cents")),
        calculation: calculation_json(calculations.outstanding_calculation(treasury, key)), empty: t("#{T}.#{key}.empty"),
        items: items.first(LIST_LIMIT).map { |item| outstanding_item_json(item, key) },
        more: (t("#{T}.and_more", count: items.size - LIST_LIMIT) if items.size > LIST_LIMIT) }
    end

    def outstanding_item_json(item, key)
      doc = item.document
      who = key == :receivables ? doc.contact&.display_name : doc.supplier.presence
      { id: doc.id, name: doc.name.presence || "–", who: who, due: t("#{T}.due", date: l(item.due_on, format: :short)),
        late: (t("#{T}.late", days: item.days_late) if item.days_late > LATE_DAYS), amount: eur(item.amount_cents) }
    end

    def planned_json
      { title: t("#{T}.planned.title"), add: t("#{T}.planned.add").delete_suffix(" →"), empty: t("#{T}.planned.empty"),
        withdraw: t("#{T}.planned.withdraw"), withdraw_confirm: t("#{T}.planned.withdraw_confirm"),
        withdrawn: t("financio.planned_expenses.destroy.destroyed"), not_yours: t("financio.planned_expenses.destroy.not_yours"),
        items: treasury.planned.map do |item|
          doc = item.document
          { id: doc.id, due: l(item.due_on, format: :short), name: doc.name,
            by: (t("#{T}.planned.by", name: doc.requested_by.display_name) if doc.requested_by),
            amount: eur(item.amount_cents), mine: doc.requested_by_id == @user.id && doc.status == "planned" }
        end }
    end
  end
end
