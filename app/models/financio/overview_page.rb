# v2 (F1b) : « En bref » (`/app/finances`), jumeau de l'écran v1
# `financio/home` (ISC-1516 → ISC-1520) : le verdict, les quatre chiffres clés
# avec leur détail, la courbe de trésorerie (la géométrie de
# `FinancioHelper#financio_treasury_chart`, la même qu'en v1), ce qui a bougé,
# les barres mois par mois et « Peut-on se fier à ces chiffres ? ». Une
# structure sans comptes ne reçoit que le cadre : l'écran le dit au lieu
# d'afficher des zéros (ISC-1511).
module Financio
  class OverviewPage < Screen
    H = "financio.home.show".freeze

    def as_json(*)
      json = { frame: frame_json(:home), title: t("#{H}.title"), subtitle: t("#{H}.subtitle") }
      return json if scope.empty?

      json.merge(verdict: verdict_json, kpis: kpis_json, chart: chart_json, moves: moves_json, bars: bars_json, trust: trust_json)
    end

    private

    def treasury = @treasury ||= Financio::Treasury.new(scope, freshness: freshness)
    def overview = @overview ||= Financio::Overview.new(scope)

    def verdict_json
      verdict = treasury.verdict
      low = treasury.lowest_projected
      threshold = treasury.safety_threshold_cents
      text =
        if verdict == :unknown then t("#{H}.verdict.unknown.text")
        else
          follow =
            if low && threshold && low.end_cents < threshold
              t("#{H}.verdict.projection_below", month: financio_month(low.month, format: :long), low: eur(low.end_cents), threshold: eur(threshold))
            elsif verdict == :tight
              t("#{H}.verdict.below_now", safety: financio_decimal(treasury.safety_months, digits: 0), threshold: eur(threshold))
            else
              t("#{H}.verdict.above", safety: financio_decimal(treasury.safety_months, digits: 0))
            end
          "#{t("#{H}.verdict.available", available: eur(treasury.available_cents), months: financio_decimal(treasury.autonomy_months))} #{follow}"
        end
      { key: verdict.to_s, title: t("#{H}.verdict.#{verdict}.title"), chip: t("#{H}.verdict.#{verdict}.chip"), text: text,
        consolidated: (t("#{H}.consolidated") if structure.nil? && structures.size > 1) }
    end

    def kpis_json
      autonomy = treasury.autonomy_months
      threshold = treasury.safety_threshold_cents
      result = overview.result_cents
      late = treasury.late_receivables
      {
        available: { label: t("#{H}.kpi.available"), value: eur(treasury.available_cents), sub: t("#{H}.kpi.available_sub"),
                     calcul: calcul_json(calculs.calcul_disponible(treasury)) },
        autonomy: { label: t("#{H}.kpi.autonomy"), value: autonomy ? t("#{H}.kpi.months", n: financio_decimal(autonomy)) : "–",
                    sub: threshold && t("#{H}.kpi.autonomy_sub", safety: financio_decimal(treasury.safety_months, digits: 0), threshold: eur(threshold)),
                    calcul: (calcul_json(calculs.calcul_autonomie(treasury)) if autonomy),
                    gauge: autonomy && gauge_json(autonomy) },
        result: { label: t("#{H}.kpi.result", year: scope.today.year), value: eur(result, signed: true), negative: result.negative?,
                  sub: t("#{H}.kpi.result_sub", previous: eur(overview.last_year_result_cents, signed: true)),
                  calcul: calcul_json(calculs.calcul_resultat(overview)) },
        outstanding: { label: t("#{H}.kpi.outstanding"),
                       to_collect: { label: t("#{H}.kpi.to_collect"), value: eur(treasury.receivables_cents),
                                     calcul: calcul_json(calculs.calcul_encours(treasury, :receivables)) },
                       to_pay: { label: t("#{H}.kpi.to_pay"), value: eur(treasury.payables_cents),
                                 calcul: calcul_json(calculs.calcul_encours(treasury, :payables)) },
                       late: late.any?,
                       late_text: late.any? ? t("#{H}.kpi.late", amount: eur(late.sum(&:amount_cents))) : t("#{H}.kpi.no_late") }
      }
    end

    # La jauge de l'autonomie face au seuil, en pourcentages (`financio/_kpi`).
    def gauge_json(autonomy)
      max = [ treasury.safety_months * 2, 6 ].max
      { fill: (autonomy.to_f / max * 100).clamp(0, 100).round(1), mark: (treasury.safety_months.to_f / max * 100).clamp(0, 100).round(1),
        verdict: treasury.verdict.to_s }
    end

    def chart_json
      geometry = financio_treasury_chart(treasury.series, threshold_cents: treasury.safety_threshold_cents)
      geometry.merge(title: t("financio.chart.title"), real: t("financio.chart.real"), projected: t("financio.chart.projected"),
                     threshold: (t("financio.chart.threshold", amount: eur(treasury.safety_threshold_cents)) if geometry[:threshold_y]),
                     aria: t("financio.chart.aria", now: eur(treasury.available_cents)))
    end

    def moves_json
      month = overview.moves_month
      { title: month ? t("#{H}.moves.title", month: financio_month(month, format: :long)) : t("#{H}.moves.title_empty"),
        items: overview.moves.map { |m| { amount: eur(m.amount_cents, signed: true), positive: m.amount_cents.positive?, label: m.label } },
        empty: t("#{H}.moves.empty"), more: t("#{H}.moves.more"), more_url: v2_url(financio_ledger_path(structure_id: structure_param)) }
    end

    # Hauteurs en pixels sur 160, comme la v1 (`financio_bar_height`).
    def bars_json
      bars = overview.bars
      max = bars.map { [ _1.revenues_cents, _1.expenses_cents ].max }.max
      { title: t("#{H}.bars.title"), revenues: t("#{H}.bars.revenues"), expenses: t("#{H}.bars.expenses"),
        items: bars.map do |bar|
          { month: financio_month(bar.month), revenues_px: financio_bar_height(bar.revenues_cents, max, 160),
            expenses_px: financio_bar_height(bar.expenses_cents, max, 160),
            tip: t("#{H}.bars.tip", month: financio_month(bar.month, format: :long), revenues: eur(bar.revenues_cents), expenses: eur(bar.expenses_cents)) }
        end }
    end

    def trust_json
      { title: t("#{H}.trust.title"), method: t("#{H}.trust.method"), method_url: financio_method_path(structure_id: structure_param),
        items: [
          { value: financio_percent(overview.reconciled_ratio), label: t("#{H}.trust.reconciled") },
          { value: freshness.known? ? l(freshness.last_bank_movement_on, format: :short) : "–", label: t("#{H}.trust.last_statement") },
          { value: overview.expenses_without_document_count.to_s, label: t("#{H}.trust.missing_documents") },
          { value: financio_percent(overview.expenses_without_pole_ratio), label: t("#{H}.trust.without_pole") }
        ] }
    end
  end
end
