# « D'où vient ce chiffre ? » (CA du 2026-10-26) : le détail de chaque montant
# calculé de la lentille Finances, hors de toute vue. L'écran v1 le rend par
# `FinancioCalculationsHelper` (qui délègue ici, sortie identique) ; l'API de l'écran
# v2 le sert tel quel. Rien ne dépend de la requête : les traductions, les
# formats et les chemins sont ceux de l'application, la structure choisie est
# passée au constructeur (`structure_param` : un id, "all", ou nil hors de la
# lentille, par exemple dans le reporting du Design Labs Dashboard).
#
# Chaque méthode `calcul_*` RACONTE un chiffre que le modèle a déjà calculé :
# elle relit les mêmes nombres (ou les pièces qui les composent) et les pose en
# lignes, avec l'opération qui les relie. Elle ne refait jamais le calcul d'une
# autre façon : un détail qui ne retomberait pas sur le chiffre affiché serait
# pire que pas de détail du tout. Les tests de `financio_calculations_test.rb`
# vérifient que chaque résultat est bien le chiffre de l'écran.
module Financio
  class Calculations
    include ActionView::Helpers::NumberHelper
    include Rails.application.routes.url_helpers
    include FinancioHelper

    attr_reader :structure_param

    def initialize(structure_param: nil)
      @structure_param = structure_param
    end

    # ── En bref et Trésorerie ────────────────────────────────────────────────

    def available_calculation(treasury)
      lines = treasury.accounts.map do |row|
        hint = row.last_movement_on ? t("financio.calcul.available.last", date: l(row.last_movement_on, format: :long)) : t("financio.calcul.available.none")
        calculation_line(row.account.name, row.balance_cents, op: "+", hint: hint)
      end
      Financio::Calculation.new(title: t("financio.calcul.available.title"), lines: lines,
                           result: calculation_line(t("financio.calcul.available.result"), treasury.available_cents, op: "="),
                           note: t("financio.calcul.available.note"),
                           links: [ Financio::Calculation.link(t("financio.calcul.links.treasury"), financio_treasury_path(financio_link_params)) ])
    end

    def autonomy_calculation(treasury)
      outflow = treasury.monthly_outflow_cents
      lines = [ calculation_line(t("financio.calcul.autonomy.available"), treasury.available_cents),
                calculation_line(t("financio.calcul.autonomy.outflow"), outflow, op: "÷") ]
      if treasury.safety_threshold_cents
        lines << calculation_line(t("financio.calcul.autonomy.threshold", months: financio_decimal(treasury.safety_months, digits: 0)),
                             treasury.safety_threshold_cents, hint: t("financio.calcul.autonomy.threshold_hint"))
      end
      Financio::Calculation.new(title: t("financio.calcul.autonomy.title"), lines: lines,
                           result: calculation_line(t("financio.calcul.autonomy.result"), nil, op: "=",
                                               value: treasury.autonomy_months ? t("financio.home.show.kpi.months", n: financio_decimal(treasury.autonomy_months)) : "–"),
                           note: t("financio.calcul.outflow_note"),
                           links: [ Financio::Calculation.link(t("financio.calcul.links.treasury"), financio_treasury_path(financio_link_params)) ])
    end

    def result_calculation(overview)
      range = overview.scope.year_to_date
      Financio::Calculation.new(
        title: t("financio.calcul.result.title", year: overview.scope.today.year),
        lines: [ calculation_line(t("financio.calcul.result.revenues"), overview.revenues_cents, op: "+"),
                 calculation_line(t("financio.calcul.result.expenses"), overview.expenses_cents, op: "−") ],
        result: calculation_line(t("financio.calcul.result.result"), nil, op: "=", value: eur(overview.result_cents, signed: true)),
        note: t("financio.calcul.result.note", from: l(range.first, format: :long), to: l(range.last, format: :long)),
        links: [ Financio::Calculation.link(t("financio.calcul.links.ledger"), financio_ledger_path(financio_link_params)) ]
      )
    end

    # Ce qu'on nous doit (:receivables) ou ce qu'on doit (:payables), pièce par pièce.
    def outstanding_calculation(treasury, kind)
      items = treasury.public_send(kind)
      Financio::Calculation.new(
        title: t("financio.calcul.outstanding.#{kind}"),
        lines: items.map { |item| line_item_calculation(item, kind) },
        result: calculation_line(t("financio.calcul.total"), treasury.public_send(:"#{kind}_cents"), op: "="),
        note: t("financio.calcul.outstanding.note_#{kind}"),
        links: [ Financio::Calculation.link(t("financio.calcul.links.treasury"), financio_treasury_path(financio_link_params)) ]
      )
    end

    # Une case de la projection : `key` est la ligne du tableau, `index` le mois
    # projeté (1 = le mois prochain), `row` la ligne `Treasury::Month`.
    def projection_calculation(treasury, key, row, index)
      month = financio_month(row.month, format: :long)
      title = t("financio.calcul.projection.#{key}", month: month)
      case key
      when :start
        previous = index == 1 ? t("financio.calcul.projection.today") : financio_month(row.month << 1, format: :long)
        Financio::Calculation.new(title: title, lines: [], note: t("financio.calcul.projection.start_note", previous: previous),
                             result: calculation_line(t("financio.calcul.projection.start_result", previous: previous), row.start_cents, op: "="))
      when :receivables, :payables, :planned
        items = treasury.items_in_month(key, index)
        Financio::Calculation.new(title: title, lines: items.map { |item| line_item_calculation(item, key) },
                             result: calculation_line(t("financio.calcul.total"), row.public_send(:"#{key}_cents"), op: "="),
                             note: (t("financio.calcul.projection.first_month_note") if index == 1))
      when :habitual, :running
        flow = key == :habitual ? :credits : :debits
        months = treasury.flow_months(flow)
        lines = months.map { |m, cents| calculation_line(financio_month(m, format: :long), cents) }
        total = months.sum(&:last)
        Financio::Calculation.new(title: title, lines: lines,
                             result: calculation_line(t("financio.calcul.projection.average", total: eur(total), months: months.size), row.public_send(:"#{key}_cents"), op: "="),
                             note: key == :running ? t("financio.calcul.outflow_note") : t("financio.calcul.projection.habitual_note"))
      when :end
        Financio::Calculation.new(
          title: title,
          lines: [ calculation_line(t("financio.treasury.show.projection.lines.start"), row.start_cents),
                   calculation_line(t("financio.treasury.show.projection.lines.receivables"), row.receivables_cents, op: "+"),
                   calculation_line(t("financio.treasury.show.projection.lines.habitual"), row.habitual_cents, op: "+"),
                   calculation_line(t("financio.treasury.show.projection.lines.payables"), row.payables_cents, op: "−"),
                   calculation_line(t("financio.treasury.show.projection.lines.planned"), row.planned_cents, op: "−"),
                   calculation_line(t("financio.treasury.show.projection.lines.running"), row.running_cents, op: "−") ],
          result: calculation_line(t("financio.treasury.show.projection.lines.end"), row.end_cents, op: "=")
        )
      end
    end

    # ── Recettes et dépenses ─────────────────────────────────────────────────

    def ledger_total_calculation(ledger, kind)
      lines = (kind == :revenues ? ledger.revenue_lines : ledger.expense_lines).select { _1.cents.positive? }
      Financio::Calculation.new(
        title: t("financio.calcul.ledger.#{kind}", from: l(ledger.range.first, format: :long), to: l(ledger.range.last, format: :long)),
        lines: lines.map { |line| calculation_line(financio_category_label(line.category), line.cents, op: "+") },
        result: calculation_line(t("financio.calcul.total"), kind == :revenues ? ledger.revenues_cents : ledger.expenses_cents, op: "="),
        note: t("financio.calcul.ledger.note"),
        links: [ Financio::Calculation.link(t("financio.calcul.links.pieces"), financio_pieces_path(financio_link_params(kind: kind, period: ledger.period))) ]
      )
    end

    def ledger_result_calculation(ledger)
      Financio::Calculation.new(
        title: t("financio.calcul.ledger.result"),
        lines: [ calculation_line(t("financio.calcul.result.revenues"), ledger.revenues_cents, op: "+"),
                 calculation_line(t("financio.calcul.result.expenses"), ledger.expenses_cents, op: "−") ],
        result: calculation_line(t("financio.calcul.result.result"), nil, op: "=", value: eur(ledger.result_cents, signed: true)),
        note: t("financio.calcul.ledger.note")
      )
    end

    def category_calculation(ledger, kind, line)
      records = ledger.records(kind, line.category)
      calculation_records(
        title: t("financio.calcul.ledger.category", category: financio_category_label(line.category)),
        records: records, total_cents: line.cents,
        link: financio_pieces_path(financio_link_params(kind: kind, period: ledger.period, category: line.unclassified? ? "none" : line.category))
      )
    end

    def person_calculation(person)
      calculation_records(title: t("financio.calcul.ledger.person", name: person.name), records: person.expenses, total_cents: person.paid_cents,
                    note: t("financio.calcul.ledger.person_note"))
    end

    # ── Pôles ────────────────────────────────────────────────────────────────

    def pole_revenues_calculation(poles, card, period)
      calculation_records(title: t("financio.calcul.poles.revenues", pole: card.pole.label), records: poles.revenues_of(card.pole),
                    total_cents: card.revenues_cents,
                    link: financio_pieces_path(financio_link_params(kind: "revenues", period: period, pole: card.pole.id)))
    end

    def pole_expenses_calculation(poles, card, period)
      rows = poles.direct_expenses_of(card.pole)
      lines = rows.map do |expense, share, shared|
        hint = [ calculation_record_date(expense), (t("financio.calcul.poles.shared", count: shared, total: eur(expense.amount_excl_vat_cents)) if shared > 1) ].compact.join(" · ")
        calculation_line(expense.name.presence || "–", share, hint: hint)
      end
      Financio::Calculation.new(title: t("financio.calcul.poles.direct", pole: card.pole.label), lines: lines,
                           result: calculation_line(t("financio.calcul.total"), card.direct_expenses_cents, op: "="),
                           note: t("financio.calcul.poles.direct_note"),
                           links: [ Financio::Calculation.link(t("financio.calcul.links.pieces"), financio_pieces_path(financio_link_params(kind: "expenses", period: period, pole: card.pole.id))) ])
    end

    def pole_contribution_calculation(card)
      Financio::Calculation.new(
        title: t("financio.calcul.poles.contribution", pole: card.pole.label),
        lines: [ calculation_line(t("financio.poles.show.card.revenues"), card.revenues_cents, op: "+"),
                 calculation_line(t("financio.poles.show.card.direct"), card.direct_expenses_cents, op: "−") ],
        result: calculation_line(t("financio.poles.show.card.contribution"), nil, op: "=", value: eur(card.contribution_cents, signed: true)),
        note: t("financio.calcul.poles.contribution_note")
      )
    end

    def pole_per_hour_calculation(card)
      Financio::Calculation.new(
        title: t("financio.calcul.poles.per_hour", pole: card.pole.label),
        lines: [ calculation_line(t("financio.poles.show.card.contribution"), nil, value: eur(card.contribution_cents, signed: true)),
                 calculation_line(t("financio.calcul.hours.total"), nil, op: "÷", value: financio_hours(card.hours),
                             hint: t("financio.calcul.hours.split", billable: financio_hours(card.billable_hours), semos: financio_hours(card.semos_hours))) ],
        result: calculation_line(t("financio.poles.show.card.per_hour"), nil, op: "=",
                            value: card.contribution_per_hour_cents ? t("financio.poles.show.card.per_hour_value", amount: eur(card.contribution_per_hour_cents)) : "–"),
        note: t("financio.calcul.poles.per_hour_note")
      )
    end

    # Une marche de la cascade : un pôle (sa contribution), le « hors pôle »
    # (les recettes sans pôle) ou les dépenses communes (par catégorie).
    def market_calculation(poles, step, period)
      case step.kind
      when :pole
        pole_contribution_calculation(poles.cards.find { _1.pole == step.pole })
      when :outside
        calculation_records(title: t("financio.calcul.poles.outside"), records: poles.revenues_without_pole, total_cents: step.cents,
                      note: t("financio.calcul.poles.outside_note"),
                      link: financio_pieces_path(financio_link_params(kind: "revenues", period: period, pole: "none")))
      when :common
        Financio::Calculation.new(title: t("financio.calcul.poles.common"),
                             lines: poles.common_lines.map { |category, cents| calculation_line(financio_category_label(category), cents, op: "+") },
                             result: calculation_line(t("financio.calcul.total"), -step.cents, op: "="),
                             note: t("financio.calcul.poles.common_note"),
                             links: [ Financio::Calculation.link(t("financio.calcul.links.pieces"), financio_pieces_path(financio_link_params(kind: "expenses", period: period, common: 1))) ])
      end
    end

    def poles_result_calculation(poles)
      Financio::Calculation.new(
        title: t("financio.calcul.poles.result"),
        lines: poles.steps.map { |step| calculation_line(step.kind == :pole ? step.label : t("financio.poles.show.waterfall.#{step.kind}"), nil, value: eur(step.cents, signed: true)) },
        result: calculation_line(t("financio.poles.show.waterfall.result"), nil, op: "=", value: eur(poles.result_cents, signed: true)),
        note: t("financio.calcul.poles.result_note")
      )
    end

    # ── Design Lab ───────────────────────────────────────────────────────────

    def dl_collected_calculation(rows, totals)
      lines = rows.select { _1.received_cents.positive? }.sort_by { -_1.received_cents }
                  .map { |row| calculation_line(row.project.name, row.received_cents, href: project_reporting_path(row.project)) }
      Financio::Calculation.new(
        title: t("financio.calcul.design_lab.received"), lines: lines,
        result: calculation_line(t("financio.calcul.total"), totals[:received_cents], op: "="),
        note: t("financio.calcul.design_lab.received_note", invoiced: eur(totals[:invoiced_cents]), to_collect: eur(totals[:invoiced_cents] - totals[:received_cents]))
      )
    end

    def dl_hours_calculation(totals)
      hours = totals[:billable_hours] + totals[:semos_hours]
      Financio::Calculation.new(
        title: t("financio.calcul.design_lab.hours"),
        lines: [ calculation_line(t("financio.calcul.hours.billable"), nil, op: "+", value: financio_hours(totals[:billable_hours])),
                 calculation_line(t("financio.calcul.hours.semos"), nil, op: "+", value: financio_hours(totals[:semos_hours])) ],
        result: calculation_line(t("financio.calcul.total"), nil, op: "=", value: financio_hours(hours)),
        note: t("financio.calcul.design_lab.hours_note")
      )
    end

    def dl_balance_calculation(row)
      lines = [ calculation_line(t("financio.calcul.design_lab.invoiced"), row.invoiced_cents, op: "+",
                            hint: t("financio.calcul.design_lab.received_hint", amount: eur(row.received_cents))),
                calculation_line(t("financio.calcul.design_lab.expenses"), row.expenses_cents, op: "−") ]
      Financio::Calculation.new(
        title: t("financio.calcul.design_lab.balance", project: row.project.name), lines: lines,
        result: calculation_line(t("financio.calcul.design_lab.net"), nil, op: "=", value: eur(row.net_cents, signed: true)),
        note: t("financio.calcul.design_lab.balance_note"),
        links: [ Financio::Calculation.link(t("financio.calcul.links.reporting"), project_reporting_path(row.project)) ]
      )
    end

    def dl_per_hour_calculation(row)
      base_label = row.quote_cents ? t("financio.calcul.design_lab.quote") : t("financio.calcul.design_lab.invoiced")
      lines = [ calculation_line(base_label, row.quote_cents || row.invoiced_cents),
                calculation_line(t("financio.calcul.design_lab.expenses"), row.expenses_cents, op: "−"),
                calculation_line(t("financio.calcul.hours.total"), nil, op: "÷", value: financio_hours(row.hours),
                            hint: t("financio.calcul.hours.split_beyond", billable: financio_hours(row.billable_hours),
                                    beyond: financio_hours(row.beyond_hours), semos: financio_hours(row.semos_hours))) ]
      Financio::Calculation.new(
        title: t("financio.calcul.design_lab.per_hour", project: row.project.name), lines: lines,
        result: calculation_line(t("financio.design_lab.show.projects.per_hour"), nil, op: "=",
                            value: t("financio.design_lab.show.projects.per_hour_value", amount: eur(row.per_hour_cents))),
        note: t("financio.calcul.design_lab.per_hour_note"),
        links: [ Financio::Calculation.link(t("financio.calcul.links.reporting"), project_reporting_path(row.project)) ]
      )
    end

    # ── Coûts et budget ──────────────────────────────────────────────────────

    # `what` : :revenues, :expenses ou :margin, la colonne du tableau.
    def training_calculation(training, what)
      lines = case what
      when :margin
        [ calculation_line(t("financio.calcul.training.revenues"), training.revenues_cents, op: "+"),
          calculation_line(t("financio.calcul.training.expenses"), training.expenses_cents, op: "−"),
          calculation_line(t("financio.calcul.training.participants"), nil, op: "÷", value: training.participants.to_s) ]
      else
        [ calculation_line(t("financio.calcul.training.#{what}"), training.public_send(:"#{what}_cents")),
          calculation_line(t("financio.calcul.training.participants"), nil, op: "÷", value: training.participants.to_s) ]
      end
      cents = what == :margin ? training.margin_cents : training.public_send(:"#{what}_cents")
      Financio::Calculation.new(
        title: t("financio.calcul.training.#{what}_title", training: training.project.name), lines: lines,
        result: calculation_line(t("financio.calcul.training.per_participant"), nil, op: "=", value: eur(training.per_participant(cents), signed: what == :margin)),
        note: t("financio.calcul.training.note"),
        links: [ Financio::Calculation.link(t("financio.calcul.links.reporting"), project_reporting_path(training.project)) ]
      )
    end

    def m2_calculation(design, rate_cents)
      lines = [ calculation_line(t("financio.calcul.m2.expenses"), design.expenses_cents) ]
      lines << if rate_cents
        calculation_line(t("financio.calcul.m2.hours", hours: financio_hours(design.hours), rate: eur(rate_cents)), design.hours_value_cents.to_i, op: "+")
      else
        calculation_line(t("financio.calcul.m2.hours_unvalued", hours: financio_hours(design.hours)), 0, op: "+")
      end
      lines << calculation_line(t("financio.calcul.m2.area"), nil, op: "÷",
                           value: t("financio.unit_costs.show.designs.m2", value: number_with_delimiter(design.area_m2.to_f.round, delimiter: " ")))
      Financio::Calculation.new(
        title: t("financio.calcul.m2.title", project: design.project.name), lines: lines,
        result: calculation_line(t("financio.unit_costs.show.designs.per_m2"), nil, op: "=", value: financio_m2_amount(design.per_m2_cents)),
        note: rate_cents ? t("financio.calcul.m2.note") : t("financio.calcul.m2.note_without_rate"),
        links: [ Financio::Calculation.link(t("financio.calcul.links.reporting"), project_reporting_path(design.project)) ]
      )
    end

    def financio_m2_amount(cents)
      t("financio.unit_costs.show.designs.per_m2_value",
        amount: number_to_currency(cents.to_i / 100.0, unit: "€", separator: ",", delimiter: " ", format: "%n %u"))
    end

    # ── Déplacements ─────────────────────────────────────────────────────────

    def km_cost_calculation(mileage)
      Financio::Calculation.new(
        title: t("financio.calcul.mileage.cost"),
        lines: [ calculation_line(t("financio.calcul.mileage.km"), nil, value: t("financio.mileage.show.km", km: number_with_delimiter(mileage.total_km, delimiter: " "))),
                 calculation_line(t("financio.calcul.mileage.rate"), nil, op: "×",
                             value: number_to_currency(mileage.rate_cents / 100.0, unit: "€", separator: ",", format: "%n %u")) ],
        result: calculation_line(t("financio.calcul.total"), mileage.cost_cents, op: "="),
        note: t("financio.calcul.mileage.note")
      )
    end

    private

    def t(key, **options) = I18n.t(key, **options)
    def l(object, **options) = I18n.l(object, **options)

    def calculation_line(label, cents, op: nil, value: nil, href: nil, hint: nil)
      Financio::Calculation.line(label: label, cents: cents, value: value, op: op, href: href, hint: hint)
    end

    def calculation_record_date(record)
      date = record.respond_to?(:invoice_date) ? (record.invoice_date || record.try(:payment_date)) : record.try(:date)
      date && l(date, format: :long)
    end

    # Une liste de pièces (relation ou tableau) qui fait un total.
    def calculation_records(title:, records:, total_cents:, link: nil, note: nil)
      shown = records.respond_to?(:limit) ? records.limit(Financio::Calculation::PANEL_LINES).to_a : records.first(Financio::Calculation::PANEL_LINES)
      count = records.respond_to?(:limit) ? records.count : records.size
      Financio::Calculation.new(
        title: title,
        lines: shown.map { |record| calculation_line(record.name.presence || "–", record.amount_excl_vat_cents, hint: calculation_record_date(record)) },
        more: count - shown.size,
        result: calculation_line(t("financio.calcul.total"), total_cents, op: "="),
        note: note || t("financio.calcul.pieces_note"),
        links: [ (Financio::Calculation.link(t("financio.calcul.links.pieces"), link) if link) ]
      )
    end

    # Une pièce d'un encours ou d'un mois projeté : nom, tiers et échéance.
    def line_item_calculation(item, kind)
      doc = item.document
      who = kind == :receivables ? doc.try(:contact)&.display_name : doc.try(:supplier).presence
      hint = [ who, t("financio.calcul.due", date: l(item.due_on, format: :long)), (t("financio.calcul.late", days: item.days_late) if item.days_late.positive?) ].compact.join(" · ")
      calculation_line(doc.name.presence || "–", item.amount_cents, hint: hint)
    end
  end
end
