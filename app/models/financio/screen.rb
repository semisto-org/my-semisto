# v2 (F1b) : ce que chaque écran Finances en React reçoit de la lentille, comme
# l'en-tête v1 (`financio/_header`) : la structure choisie et la liste des
# structures, la fraîcheur des chiffres (avant tout chiffre, ISC-1512) et
# « Poser une question ». Les écrans s'en
# dérivent et ajoutent leurs chiffres ; chaque montant calculé porte son
# « D'où vient ce chiffre ? » (`calculation_json`, depuis `Financio::Calculations`).
#
# Les textes sont ceux de la v1 (mêmes clés i18n), les montants sont formatés
# ici (`FinancioHelper#eur`) : l'écran n'a rien à recalculer ni à reformuler.
module Financio
  class Screen
    include ActionView::Helpers::NumberHelper
    include Rails.application.routes.url_helpers
    include FinancioHelper

    ALL = "all".freeze
    # The tabs live on the screen (frontend/src/pages/finances/tabs.ts): it opens some of its pages without this lens.
    V2 = { home: "/app/finances", records: "/app/finances/records", treasury: "/app/finances/treasury", ledger: "/app/finances/ledger", poles: "/app/finances/poles", semos: "/app/finances/semos",
           decide: "/app/finances/decide", unit_costs: "/app/finances/costs-and-budget",
           mileage: "/app/finances/mileage", method: "/app/finances/method" }.freeze
    # Les liens que `Financio::Calculations` écrit vers la v1 (ils servent aussi
    # l'écran v1) : en v2, ceux dont l'écran existe s'ouvrent en v2.
    V1_TO_V2 = { "/financio/treasury" => "/app/finances/treasury", "/financio/ledger" => "/app/finances/ledger",
                 "/financio/documents" => "/app/finances/records", "/financio/poles" => "/app/finances/poles", "/financio/semos" => "/app/finances/semos", "/financio/decide" => "/app/finances/decide",
                 "/financio/costs-and-budget" => "/app/finances/costs-and-budget",
                 "/financio/mileage" => "/app/finances/mileage", "/financio/methodology" => "/app/finances/method", "/financio" => "/app/finances" }.freeze

    attr_reader :hub, :structures, :structure, :scope, :freshness

    # Même choix que `Financio::BaseController` : "all" pour toutes, l'id d'une
    # structure du hub, sinon la structure par défaut du hub.
    def initialize(hub:, structure_id: nil, today: Date.current)
      @hub = hub
      @structures = hub.structures.ordered.to_a
      requested = structure_id.to_s
      @structure =
        if requested == ALL then nil
        elsif requested.present? then @structures.find { _1.id.to_s == requested } || Structure.default_for(hub)
        else Structure.default_for(hub)
        end
      @scope = Financio::Scope.new(hub: hub, structure: @structure, today: today)
      @freshness = Financio::Freshness.new(@scope)
    end

    def structure_param = @structure ? @structure.id : ALL
    def calculations = @calculations ||= Financio::Calculations.new(structure_param: structure_param)

    def frame_json
      { structure_id: structure_param.to_s, structure_name: @structure&.name || t("financio.structures.all"),
        structures: structures_json, empty: @scope.empty?, freshness: freshness_json,
        ask_url: ask_url }
    end

    # Un détail, tel que le dessine `financio/_calculation` : les lignes du panneau
    # (12 au plus, puis « et N autres »), celles de la bulle en sont les 5
    # premières, et chaque montant déjà formaté.
    def calculation_json(calculation)
      return nil unless calculation

      { title: calculation.title, open_label: t("financio.calcul.open", title: calculation.title),
        lines: calculation.panel_lines.map { line_json(_1) },
        more: calculation.panel_more, more_text: (t("financio.calcul.more", count: calculation.panel_more) if calculation.panel_more.positive?),
        hover_count: Financio::Calculation::HOVER_LINES,
        hover_more_text: (t("financio.calcul.more", count: calculation.hover_more) if calculation.hover_more.positive?),
        result: calculation.result && line_json(calculation.result), note: calculation.note.presence,
        links: calculation.links.map { { label: _1.label, url: v2_url(_1.href) } }, click_hint: t("financio.calcul.click") }
    end

    # Le choix de la période (v1 `financio/_period_switcher`) : l'écran en fait
    # des liens qui gardent la structure et les filtres.
    def periods_json(current)
      { label: t("financio.periods.label"),
        items: Financio::Ledger::PERIODS.map do |period|
          { key: period, label: t("financio.periods.#{period}", year: scope.today.year - (period == "last_year" ? 1 : 0)), current: period == current }
        end }
    end

    private

    def t(key, **options) = I18n.t(key, **options)
    def l(object, **options) = I18n.l(object, **options)

    def line_json(line)
      { op: line.op, label: line.label, value: line.value || (line.cents && eur(line.cents)), url: v2_url(line.href), hint: line.hint.presence }
    end

    def v2_url(url)
      return url if url.blank?

      path, query = url.split("?", 2)
      target = V1_TO_V2[path]
      target ? [ target, query ].compact.join("?") : url
    end

    def structures_json
      return [] unless @structures.size > 1

      @structures.map { |s| { id: s.id.to_s, name: s.name, empty: Financio::Scope.new(hub: hub, structure: s).empty? } } +
        [ { id: ALL, name: t("financio.structures.all"), empty: false } ]
    end

    def freshness_json
      if @scope.empty?
        { state: "empty", title: t("financio.freshness.empty_title", structure: @structure&.name || t("financio.structures.all")),
          text: t("financio.freshness.empty_body") }
      elsif @freshness.stale?
        { state: "stale", title: t("financio.freshness.stale_title", date: l(@freshness.last_bank_movement_on, format: :long)),
          text: t("financio.freshness.stale_body", days: @freshness.days_old) }
      elsif @freshness.known?
        { state: "fresh", text: t("financio.freshness.fresh", date: l(@freshness.last_bank_movement_on, format: :long)) }
      else
        { state: "unknown" }
      end
    end

    def ask_url
      board = hub.hq_project&.tools&.find_by(kind: "message_board")&.root_recording
      board && new_message_board_message_path(board)
    end
  end
end
