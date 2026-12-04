# v2 (F5) : « Les Semos » (`/app/finances/semos`), jumeau de l'écran v1
# `financio/semos` (ISC-1606, ISC-1610) : les quatre chiffres du groupe de
# pilotage, la vérification du registre, ce que le contrôle nocturne a retenu
# (à valider ou écarter, par `PATCH /financio/semos/flags/:id/clear|reject`),
# les douze mois, les absorbés par pôle et l'historique reconnu. Des totaux
# seulement : aucun solde personnel. Les Semos n'ont pas de structure : le
# tableau porte sur tout le hub (le cadre garde le choix de structure pour la
# navigation de la lentille).
module Financio
  class SemosPage < Screen
    M = "financio.semos.show".freeze

    # `viewer` : la personne qui regarde. Ses propres lignes retenues restent
    # dans la liste (elle voit ce qui attend) mais sans geste : `own` le dit,
    # quelqu'un d'autre décide (`SemosFlag#own_for?`). `alone` : personne
    # d'autre n'a le droit Finances, la phrase dit alors quoi faire.
    def initialize(viewer: Current.user, **)
      super(**)
      @viewer = viewer
    end

    def as_json(*)
      @board = Financio::SemosBoard.new(hub)
      json = { frame: frame_json(:semos), title: t("#{M}.title"), subtitle: t("#{M}.subtitle"), open: @board.open? }
      return json.merge(not_open: t("#{M}.not_open")) unless @board.open?

      json.merge(kpis: kpis_json, chain: chain_json, flags: flags_json, months: months_json, poles: poles_json, history: history_json)
    end

    private

    def semos(cents) = t("#{M}.amount", amount: ::Semos.amount(cents))
    def ratio(value) = value ? financio_decimal(value, digits: 2) : "–"

    def kpis_json
      totals = @board.totals
      policy = @board.policy
      [ { key: "circulation", label: t("#{M}.kpi.circulation"), value: semos(@board.circulation_cents),
          sub: t("#{M}.kpi.circulation_sub", count: @board.active_wallets), good: false },
        { key: "pot", label: t("#{M}.kpi.pot"), value: semos(@board.pot_cents),
          sub: (t("#{M}.kpi.pot_sub", rate: ::Semos.percent(policy.invoice_fee_rate_bp)) if policy), good: false },
        { key: "ratio", label: t("#{M}.kpi.ratio"), value: ratio(totals[:ratio]),
          sub: totals[:absorbed].positive? ? t("#{M}.kpi.ratio_sub", target: financio_decimal(Financio::SemosBoard::TARGET_RATIO)) : t("#{M}.kpi.ratio_none"),
          good: totals[:ratio].present? && totals[:ratio] >= Financio::SemosBoard::TARGET_RATIO },
        { key: "floor", label: t("#{M}.kpi.floor"), value: @board.at_floor.to_s,
          sub: (t("#{M}.kpi.floor_sub", floor: ::Semos.amount(policy.member_floor_cents)) if policy), good: false } ]
    end

    def chain_json
      chain = @board.chain
      { ok: chain.ok?, text: chain.ok? ? t("#{M}.chain_ok", count: number_with_delimiter(chain.checked, delimiter: " ")) : t("#{M}.chain_broken", sequence: chain.broken_at) }
    end

    def flags_json
      someone = t("#{M}.flags.someone")
      labels = %w[title hint empty clear reject note_label note_placeholder reject_submit reviewed_title own own_alone].index_with { t("#{M}.flags.#{_1}") }
      { labels: labels, cleared: t("financio.semos.flags.cleared"), rejected: t("financio.semos.flags.rejected"),
        note_required: t("semos.flags.errors.note_required").upcase_first,
        to_review: @board.flags_to_review.map { |f| { id: f.id, user: f.user&.full_name || someone, line: f.line_label, reason: f.reason, own: f.own_for?(@viewer),
                                                       alone: f.own_for?(@viewer) && f.other_finance_reviewers.empty? } },
        reviewed: @board.flags_reviewed.map do |f|
          { id: f.id, user: f.user&.full_name || someone, line: f.line_label, cleared: f.status == "cleared",
            decision: t("#{M}.flags.decision.#{f.status}", by: f.reviewed_by&.display_name || "–", date: ::Semos.date(f.reviewed_at.to_date)) }
        end }
    end

    def months_json
      totals = @board.totals
      { title: t("#{M}.months.title"), hint: t("#{M}.months.hint"),
        columns: %w[month created exchanged melted absorbed ratio].index_with { t("#{M}.months.#{_1}") },
        rows: @board.months.map do |m|
          parts = m.created_by_kind.reject { |_, cents| cents.zero? }
          { month: financio_month(m.month, format: :long), created: ::Semos.amount(m.created_cents),
            created_parts: parts.any? ? parts.map { |kind, cents| "#{::Semos.amount(cents)} #{t("#{M}.kinds.#{kind}")}" }.join(" · ") : nil,
            exchanged: ::Semos.amount(m.exchanged_cents), melted: ::Semos.amount(m.melted_cents), absorbed: ::Semos.amount(m.absorbed_cents), ratio: ratio(m.ratio) }
        end,
        total: { label: t("#{M}.months.total"), created: ::Semos.amount(totals[:created]), exchanged: ::Semos.amount(totals[:exchanged]),
                 melted: ::Semos.amount(totals[:melted]), absorbed: ::Semos.amount(totals[:absorbed]), ratio: ratio(totals[:ratio]) } }
    end

    def poles_json
      { title: t("#{M}.poles.title"), empty: t("#{M}.poles.empty"),
        items: @board.poles.map { |pole| { label: pole.label, color: financio_pole_hex(pole), value: semos(@board.months.sum { _1.absorbed_by_pole[pole].to_i }) } } }
    end

    def history_json
      history = @board.history
      return nil unless history&.hours_cents&.positive?

      { title: t("#{M}.history.title"),
        hint: t("#{M}.history.hint", date: ::Semos.date(history.cutoff_on), spread: SemosCharter.spread_text(history.spread_months), first: ::Semos.date(history.first_month)),
        items: [ { label: t("#{M}.history.hours"), value: t("#{M}.history.hours_value", hours: ::Semos.amount(history.hours_cents)),
                   sub: t("#{M}.history.people", count: history.people, with_wallet: history.with_wallet) },
                 { label: t("#{M}.history.granted"), value: semos(history.granted_cents), sub: nil },
                 { label: t("#{M}.history.left"), value: semos(history.left_cents), sub: nil },
                 { label: t("#{M}.history.monthly"), value: semos(history.monthly_cents), sub: t("#{M}.history.monthly_sub") } ] }
    end
  end
end
