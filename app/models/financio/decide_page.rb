# v2 (F6) : « Décider ensemble » (`/app/finances/decide`), jumeau de l'écran v1
# `financio/decide` (ISC-1542 → ISC-1546) : les signaux recalculés à chaque
# affichage, le brouillon « Et si… ? » (sa projection de départ : l'écran
# recalcule la marge dans le navigateur, rien n'est enregistré), et les deux
# gestes (signaler une dépense prévue, poser la question au QG).
module Financio
  class DecidePage < Screen
    D = "financio.decide.show".freeze
    LEVELS = { watch: "watch", act: "act", follow: "follow" }.freeze

    def initialize(**options)
      super
      @treasury = Financio::Treasury.new(scope, freshness: freshness)
      @signals = Financio::Signals.new(scope, treasury: @treasury).all
    end

    def as_json(*)
      { frame: frame_json(:decide), title: t("#{D}.title"), subtitle: t("#{D}.subtitle"),
        signals: { title: t("#{D}.signals.title"), none: t("#{D}.signals.none"), items: @signals.map { signal_json(_1) } },
        simulator: simulator_json, actions: actions_json }
    end

    private

    def signal_json(signal)
      p = signal.params
      base = { key: signal.key.to_s, level: signal.level.to_s, level_label: t("#{D}.levels.#{signal.level}") }
      base.merge(
        case signal.key
        when :below_threshold
          moves = []
          moves << { label: t("#{D}.below_threshold.move_late"), url: nil } if @signals.any? { _1.key == :late_receivables }
          moves << { label: t("#{D}.below_threshold.move_planned"), url: v2(:treasury) } if p[:planned_cents].positive?
          moves << { label: t("#{D}.below_threshold.move_simulate"), url: nil }
          { title: t("#{D}.below_threshold.title", month: financio_month(p[:month], format: :long)),
            body: [ t("#{D}.below_threshold.body", projected: eur(p[:projected_cents]), threshold: eur(p[:threshold_cents])),
                    (t("#{D}.below_threshold.planned", planned: eur(p[:planned_cents])) if p[:planned_cents].positive?) ].compact.join(" "),
            items: [], moves: moves }
        when :late_receivables
          { title: t("#{D}.late_receivables.title", count: p[:count], amount: eur(p[:amount_cents])), body: nil,
            items: p[:items].first(4).map do |item|
              { label: [ item.document.name, item.document.contact&.display_name ].compact_blank.join(" · "),
                days: t("#{D}.late_receivables.days", days: item.days_late), amount: eur(item.amount_cents) }
            end,
            moves: [ { label: t("#{D}.late_receivables.move"), url: nil } ] }
        when :pending_quotes
          { title: t("#{D}.pending_quotes.title", count: p[:count], amount: eur(p[:amount_cents])), body: t("#{D}.pending_quotes.body"),
            items: [], moves: [ { label: t("#{D}.pending_quotes.move"), url: conceptio_reporting_path } ] }
        when :missing_documents
          { title: t("#{D}.missing_documents.title", count: p[:count]), body: t("#{D}.missing_documents.body"), items: [],
            moves: [ { label: t("#{D}.missing_documents.move"), url: "/app/finances/records?#{{ structure_id: structure_param, kind: "expenses" }.to_query}" } ] }
        end
      )
    end

    def v2(key) = "#{V2[key]}?#{{ structure_id: structure_param }.to_query}"

    # Le point de départ du brouillon, en centimes : la projection de la
    # Trésorerie et le seuil. Sans seuil, ou sans comptes, pas de brouillon (v1).
    def simulator_json
      threshold = @treasury.safety_threshold_cents
      return nil if threshold.nil? || scope.empty?

      projection = @treasury.projection
      { title: t("#{D}.simulator.title"), hint: t("#{D}.simulator.hint", structure: structure&.name || t("financio.structures.all")),
        spend: t("#{D}.simulator.spend"), spend_hint: t("#{D}.simulator.spend_hint"),
        extra: t("#{D}.simulator.extra"), extra_hint: t("#{D}.simulator.extra_hint"),
        margin: t("#{D}.simulator.margin"), ok: t("#{D}.simulator.ok"), below: t("#{D}.simulator.below"),
        threshold_label: t("#{D}.simulator.threshold", amount: eur(threshold)), method: t("#{D}.simulator.method"),
        threshold_cents: threshold, spend_max_cents: 1_000_000, extra_max_cents: 1_500_000, step_cents: 10_000,
        months: projection.map { { label: financio_month(_1.month, format: :long), end_cents: _1.end_cents } } }
    end

    def actions_json
      { title: t("#{D}.actions.title"),
        body: t("#{D}.actions.body", months: financio_decimal(Financio::Settings.safety_months(hub), digits: 1)),
        planned: t("#{D}.actions.planned"),
        planned_url: "/app/finances/planned-expenses/new?#{{ structure_id: structure_param }.to_query}",
        ask: t("#{D}.actions.ask"), ask_url: ask_url }
    end
  end
end
