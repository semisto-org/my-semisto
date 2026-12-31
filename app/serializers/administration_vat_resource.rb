# v2 : la page « TVA » d'Administratif (A13, le trimestre), pour l'écran React
# `/app/administration/vat`. Tout ce que l'écran v1 `administratio/tva#show` montre
# et calcule, sans rien recalculer ici : chaque montant vient de `VatReturn`, au
# cent, comme la v1 (synthèse, complétude, grilles, ventilation par taux, dont
# la TVA non déductible, dépôt) ; les pièces du trimestre viennent des mêmes
# listes (`records_expenses`, `records_revenues`, `records_shop`) avec leurs manques
# (`record_issues`) et leur verrou d'exercice (`fiscal_locked?`).
#
# Les montants sont en cents. Les libellés sont ceux de la v1 (i18n), sauf ceux
# qui portaient un tiret cadratin : l'écran v2 écrit les siens.
class AdministrationVatResource
  TABS = %w[expenses revenues shop].freeze
  LABEL_KEYS = { "expenses" => "depenses", "revenues" => "recettes", "shop" => "shop" }.freeze
  # Ce que l'écran v1 liste au plus sous chaque contrôle de complétude.
  PREVIEW_CHECK = 20

  # `filters` : { structures:, structure:, exercice:, exercices:, trimestres:, trimestre: }
  def initialize(vat:, filters:, tab:, to_fix:, admin:, columns: nil)
    @vat, @filters, @tab, @to_correct, @admin, @columns = vat, filters, tab, to_fix, admin, columns
  end

  def serialize
    {
      subtitle: I18n.t("administratio.tva.subtitle"),
      filters: filters_json,
      franchise: (franchise_json if @vat.franchise?),
      lock: lock_json,
      summary: summary_json,
      completeness: completeness_json,
      grids: (grids_json unless @vat.franchise?),
      allocation: allocation_json,
      upload: (upload_json unless @vat.franchise?),
      records: records_json,
      options: options_json,
      gestures: { correct_records: true, submit: @admin },
      links: {
        # Tout est en React : les listes du trimestre, le listing annuel des clients et la
        # structure. Le fichier Intervat est un fichier, rendu par Rails (`/api/v1/administratio/vat/intervat`).
        expenses: "/app/administration/expenses?#{{ quarter: quarter.key, fiscal_year: quarter.year, structure_id: structure&.id }.compact.to_query}",
        revenues: "/app/administration/revenues?#{{ quarter: quarter.key, fiscal_year: quarter.year, structure_id: structure&.id }.compact.to_query}",
        listing: Administratio::ReactLinks.to("vat/listing", structure_id: structure&.id, year: quarter.year),
        # Retélécharger reprend la restitution demandée au dépôt ; avant le dépôt,
        # un crédit (solde en faveur du hub) peut la demander, comme la case v1.
        intervat: intervat_url(restitution: @vat.declaration&.restitution_requested?),
        intervat_refund: (intervat_url(restitution: true) if @vat.declaration.nil? && @vat.balance.negative?),
        structures: "/app/administration/structures"
      }
    }
  end

  # Une pièce telle que sa rangée du tableau la montre (réponse d'une correction).
  def record(p) = p.is_a?(Expense) ? expense_json(p) : revenue_json(p)

  private

  def intervat_url(restitution:)
    "/api/v1/administratio/vat/intervat?#{{ quarter: quarter.key, structure_id: structure&.id, refund: ("1" if restitution) }.compact.to_query}"
  end

  def quarter = @vat.quarter
  def structure = @vat.structure
  def h = ApplicationController.helpers
  def tr(key, **opts) = I18n.t(key, **opts)

  def filters_json
    f = @filters
    {
      structures: f[:structures].map { |s| { id: s.id, name: s.name } },
      structure_id: structure&.id,
      fiscal_year: f[:fiscal_year],
      fiscal_years: f[:fiscal_years],
      quarters: f[:quarters].map { |q| { key: q.key, label: q.label } },
      quarter: { key: quarter.key, label: quarter.label, start: quarter.range.first.iso8601,
                   finish: quarter.range.last.iso8601, due_date: quarter.due_on.iso8601 }
    }
  end

  def franchise_json
    { title: tr("administratio.tva.franchise_title", structure: structure.name), help: tr("administratif.tva.franchise_aide") }
  end

  # L'exercice clôturé qui couvre le trimestre : ses pièces ne se corrigent plus.
  def lock_json
    return nil unless structure
    year = [ quarter.range.first, quarter.range.last ].filter_map { |d| FiscalYear.closed_covering(structure.id, d) }.first
    return nil unless year
    message = Expense.new.tap { |e| e.errors.add(:base, :fiscal_year_closed, label: year.label, structure: structure.name) }.errors.full_messages.first
    { fiscal_year: year.label, message: message }
  end

  def summary_json
    balance = @vat.balance
    {
      revenues_excl_vat: @vat.revenues_ht_total, revenues_incl_vat: @vat.revenues_ttc_total,
      expenses_excl_vat: @vat.expenses_ht_total, expenses_incl_vat: @vat.expenses_ttc_total,
      result_excl_vat: @vat.revenues_ht_total - @vat.expenses_ht_total,
      balance: balance, direction: balance.positive? ? "a_payer" : "a_recuperer",
      balance_label: tr(balance.positive? ? "administratio.tva.kpi_balance_due" : "administratio.tva.kpi_balance_credit"),
      verdict: (unless @vat.franchise?
                  amount = h.eur_cents(balance.abs)
                  { text: tr(balance.positive? ? "administratio.tva.callout_pay" : "administratio.tva.callout_refund", amount: amount, quarter: quarter.label),
                    account: (tr("administratio.tva.callout_pay_account") if balance.positive?) }
                end)
    }
  end

  def completeness_json
    {
      ready: @vat.ready?,
      message: (tr("administratio.tva.ready") if @vat.ready?),
      checks: @vat.completeness_checks.map do |c|
        { key: c[:key].to_s, label: tr("administratio.tva.checks.#{c[:key]}"), number: c[:items].size,
          elements: c[:items].first(PREVIEW_CHECK).map { |i| element_check(i) },
          other: [ c[:items].size - PREVIEW_CHECK, 0 ].max }
      end
    }
  end

  def element_check(item)
    case item
    when Expense
      { kind: "depense", id: item.id, label: item.name.presence || tr("administratio.tva.untitled"), amount: item.total_incl_vat_cents,
        url: Administratio::ReactLinks.expense_to_edit(item.id) }
    when Revenue
      { kind: "recette", id: item.id, label: item.name.presence || tr("administratio.tva.untitled"), amount: item.total_incl_vat_cents,
        url: Administratio::ReactLinks.revenue_to_edit(item.id) }
    else # Transaction : à rapprocher
      { kind: "mouvement", id: item.id, label: item.counterpart.presence || item.memo.presence || tr("administratio.tva.untitled"),
        date: item.date&.iso8601, account: item.cash_account&.name, memo: (item.memo if item.memo.present? && item.memo != item.counterpart),
        amount: item.amount_cents, url: Administratio::ReactLinks.rapprochement(record: item.id, fiscal_year: quarter.year, structure_id: structure&.id) }
    end
  end

  # Les grilles dans l'ordre et avec les mêmes conditions d'affichage que la v1 :
  # les grilles de notes de crédit et de régularisation n'y sont que non nulles.
  def grids_json
    grid = ->(code, total: false) { { code: code, label: tr("administratio.tva.grids.g#{code}"), amount: @vat.public_send(:"grid_#{code}"), total: total } }
    nonnul = ->(code) { @vat.public_send(:"grid_#{code}").nonzero? }
    outputs = (%w[00 01 02 03 44] + (nonnul.("49") ? %w[49] : [])).map { |c| grid.(c) } +
              (%w[54] + (nonnul.("61") ? %w[61] : []) + (nonnul.("64") ? %w[64] : [])).map { |c| grid.(c, total: true) }
    entries = (%w[81 82] + (nonnul.("85") ? %w[85] : []) + %w[86 88 87]).map { |c| grid.(c) } +
              (%w[55 56] + (nonnul.("63") ? %w[63] : []) + %w[59] + (nonnul.("62") ? %w[62] : [])).map { |c| grid.(c, total: true) }
    {
      exits: outputs, entries: entries,
      out_of_scope: { label: tr("administratio.tva.out_of_scope"), amount: @vat.out_of_scope_total },
      balances: %w[71 72].map { |c| grid.(c, total: true) },
      note: tr("administratio.tva.intracom_note")
    }
  end

  # La ventilation par taux, et sa ligne de total telle que la v1 la calcule
  # (TVA des recettes = grille 54). « TVA non déductible » y a sa ligne : le
  # HTVA porte tout le coût, la TVA est nulle, rien n'entre en grille 59.
  def allocation_json
    {
      rows: @vat.rate_breakdown.map do |r|
        { rate: r[:rate], label: tr("administratio.tva.rates.#{r[:rate]}", default: "#{r[:rate]} %"),
          expenses_excl_vat: r[:expenses_ht], expenses_vat: r[:expenses_vat], revenues_excl_vat: r[:revenues_ht], revenues_vat: r[:revenues_vat] }
      end,
      total: { expenses_excl_vat: @vat.expenses_ht_total, expenses_vat: @vat.expenses.sum(&:vat_cents),
               revenues_excl_vat: @vat.revenues_ht_total, revenues_vat: @vat.grid_54 },
      empty: (tr("administratio.tva.empty_body") if @vat.rate_breakdown.empty?)
    }
  end

  def upload_json
    declaration = @vat.declaration
    export = VatReturnIntervat.new(@vat)
    {
      due_date: quarter.due_on.iso8601,
      past_due_date: quarter.due_on < Date.current,
      adjustments: adjustments_json,
      declaration: (if declaration
                      VatDeclarationResource.new(declaration).serializable_hash.merge(
                        "overdue" => declaration.late?, "to_pay" => declaration.to_pay?, "paid" => declaration.paid?,
                        "gaps" => declaration.drift(@vat).map { |g, (before, after)| { code: g, label: tr("administratio.tva.grids.g#{g}"), filed: before, computed: after } }
                      )
                    end),
      intervat: { ready: export.ready?,
                  missing: export.missing.map { |k| tr("administratio.tva.intervat_missing.#{k}", structure: structure&.name) },
                  url: "/api/v1/administratio/vat/intervat?quarter=#{quarter.key}&structure_id=#{structure&.id}" }
    }
  end

  # Les régularisations du trimestre (grilles 61 et 62), comme la v1 les liste
  # sous les grilles ; elles entrent dans le solde et le fichier Intervat. Les
  # ajouter ou les retirer est réservé aux admins du hub (`vat-adjustments`).
  def adjustments_json
    {
      rows: @vat.adjustments.map do |a|
        { id: a.id, grid: a.grid, label: tr("administratio.tva.grids.g#{a.grid}"), amount: a.amount_cents, reason: a.reason }
      end,
      grids: VatAdjustment::GRIDS.map { |g| { code: g, label: tr("administratio.tva.grids.g#{g}") } },
      # Comme les pièces : un trimestre d'un exercice clôturé ne se régularise plus.
      editable: @admin && lock_json.nil?
    }
  end

  def records_json
    lists = { "expenses" => @vat.records_expenses, "revenues" => @vat.records_revenues, "shop" => @vat.records_shop }
    rows = lists.fetch(@tab)
    rows = rows.select { |p| @vat.record_issue?(p) } if @to_correct
    {
      tab: @tab, to_fix: @to_correct, columns: @columns,
      tabs: lists.map do |key, list|
        { key: key, label: tr("administratio.tva.pieces.onglets.#{LABEL_KEYS.fetch(key)}"), number: list.size, to_fix: list.count { |p| @vat.record_issue?(p) } }
      end,
      rows: rows.map { |p| record(p) },
      empty: (@to_correct ? tr("administratio.tva.pieces.vide_a_corriger") : tr("administratio.tva.pieces.vide.#{LABEL_KEYS.fetch(@tab)}") if rows.empty?)
    }
  end

  def missing(p)
    @vat.record_issues(p).map do |i|
      { key: i[:key].to_s, level: i[:level].to_s, label: tr("administratio.tva.pieces.manques.#{i[:key]}"),
        help: tr("administratio.tva.pieces.manques_titre.#{i[:key]}"),
        fields: AdministratioVatHelper::VAT_MISSING_FIELD.fetch(i[:key], []) }
    end
  end

  # Les champs que la cellule laisse corriger : la liste blanche de la v1, moins
  # le taux d'une pièce à plusieurs taux (ses lignes se corrigent dans la fiche).
  # Dans un exercice clôturé, seuls restent ceux que le verrou laisse libres
  # (`FiscalYearGuarded`) : le statut, l'affectation analytique (pôles) et le
  # n° TVA, qui s'écrit sur le contact et non sur la pièce.
  def fields(p, kind)
    list = Administratio::VatRecordsWriting::FIELDS.fetch(kind)
    list &= p.fiscal_free_attributes + %w[pole_ids vat_number] if p.fiscal_locked?
    list -= %w[vat_rate] if p.multi_rate?
    list -= %w[supply_nature] if kind == "expense" && p.billing_zone == "belgium"
    list
  end

  def rate(p) = { value: p.vat_rate, label: h.vat_rate_cell(p), multi: p.multi_rate? }

  def expense_json(e)
    number = e.supplier_contact&.vat_number
    {
      kind: "depense", id: e.id, date: e.invoice_date&.iso8601, label: e.name.to_s,
      counterpart: e.supplier.presence || e.supplier_contact&.display_name, vat_number: number.presence,
      rate: rate(e), zone: e.billing_zone, zone_label: tr("administratio.expenses.zone_label.#{e.billing_zone}"),
      nature: (e.supply_nature if e.billing_zone != "belgium"),
      kind_label: (tr("administratio.expenses.supply_nature_label.#{e.supply_nature}") if e.billing_zone != "belgium" && e.supply_nature.present?),
      autoliquidation: e.eu_vat_rate.presence, type: e.expense_type, type_label: tr("administratio.expenses.type_label.#{e.expense_type}"),
      category: e.category.presence, poles: e.poles.map { |p| { id: p.id, label: p.label } },
      status: e.status, status_label: h.expense_status_badge(e.status).last,
      **receipt(e),
      ht: e.amount_excl_vat_cents, vat: e.vat_cents, vat_reverse_charged: e.eu_vat_cents.to_i, ttc: e.total_incl_vat_cents,
      number: (e.piece_reference if e.numbered?),
      missing: missing(e), locked: e.fiscal_locked?, fields: fields(e, "expense"),
      url: Administratio::ReactLinks.expense(e.id)
    }
  end

  def revenue_json(r)
    {
      kind: @vat.shop_revenue?(r) ? "shop" : "recette", id: r.id, date: r.date&.iso8601, label: r.name.to_s,
      counterpart: r.contact&.display_name, vat_number: r.contact&.vat_number.presence,
      rate: rate(r), section: r.legal_rubric,
      section_label: tr("administratio.fiscal_years.pdf.rubrics.#{r.legal_rubric}", default: r.legal_rubric.to_s.humanize),
      category: r.category.presence, pole: (r.pole && { id: r.pole.id, label: r.pole.label }),
      status: r.status, status_label: h.revenue_status_badge(r.status).last,
      **receipt(r),
      ht: r.amount_excl_vat_cents, vat: r.vat_cents, ttc: r.total_incl_vat_cents,
      number: (r.piece_reference if r.numbered?),
      missing: missing(r), locked: r.fiscal_locked?, fields: fields(r, "revenue"),
      url: Administratio::ReactLinks.revenue(r.id)
    }
  end

  # La cellule « Pièce » de la v1 (`administratio/_cellule_justificatif`) : les
  # justificatifs joints (la forme de la fiche d'A2, le premier s'ouvre), s'il en
  # faut un, et l'origine interne (comptoir, inscription, cotisation) qui fait le
  # badge « Interne » : l'app est elle-même la pièce.
  def receipt(p)
    origin = p.try(:origine_interne).presence
    {
      documents: p.documents.attachments.map do |a|
        { id: a.id, name: a.filename.to_s, url: PATHS.rails_blob_path(a, disposition: "inline", only_path: true) }
      end,
      receipt_required: p.receipt_required?,
      origine_interne: origin,
      internal_origin_label: (tr("administratio.liste.justificatif.interne_titre.#{origin}") if origin)
    }
  end

  PATHS = Rails.application.routes.url_helpers

  # Les choix des cellules, comme les listes de la v1.
  def options_json
    hub = @vat.hub
    option = ->(value, label) { { value: value, label: label } }
    {
      expense_rate: hub.expense_vat_rate_options.map { |r| option.(r, h.vat_rate_label(r)) },
      revenue_rate: hub.vat_rate_options.map { |r| option.(r, h.vat_rate_label(r)) },
      zones: Expense::BILLING_ZONES.map { |z| option.(z, tr("administratio.expenses.zone_label.#{z}")) },
      kinds: Expense::SUPPLY_NATURES.map { |n| option.(n, tr("administratio.expenses.supply_nature_label.#{n}")) },
      # Hors Belgique, l'autoliquidation vide est un manque ; en Belgique (le
      # cocontractant), elle est simplement « aucune », comme la cellule v1
      # (dont le libellé, `administratio.expenses.none`, est « Aucun »).
      autoliquidation: [ option.("", tr("administratio.tva.pieces.autoliquidation_vide")) ] + hub.vat_rates.map { |r| option.(r, "#{r} %") },
      autoliquidation_belgique: [ option.("", tr("administratif.tva.autoliquidation_aucune")) ] + hub.vat_rates.map { |r| option.(r, "#{r} %") },
      types: Expense::EXPENSE_TYPES.map { |k| option.(k, tr("administratio.expenses.type_label.#{k}")) },
      expense_statuses: Expense::STATUSES.map { |s| option.(s, h.expense_status_badge(s).last) },
      revenue_statuses: Revenue::STATUSES.map { |s| option.(s, h.revenue_status_badge(s).last) },
      sections: Revenue::LEGAL_RUBRICS.map { |k| option.(k, tr("administratio.fiscal_years.pdf.rubrics.#{k}", default: k.humanize)) },
      poles: hub.poles.where(enabled: true).order(:position).map { |p| { id: p.id, label: p.label } },
      expense_categories: FinanceCategory.labels_for(hub, "expense"),
      revenue_categories: FinanceCategory.labels_for(hub, "revenue"),
      contacts: h.vat_proposed_contacts(hub)
    }
  end
end
