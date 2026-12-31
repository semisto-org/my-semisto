# v2 : l'ACCUEIL d'Administratif en React (`/app/administration`), tel que
# l'écran v1 `Administratio::OverviewController#show` le compose : les
# indicateurs de la période (recettes, dépenses, résultat, caisse) avec leur
# écart à l'an passé et leur courbe mensuelle, l'argent en suspens
# (`OutstandingPayments`), ce qui demande un geste et les échéances
# (`AdministratioHome`), les pièces récentes ; et, pour la coquille de la
# lentille, la barre (groupes, entrées et badges de `AdministratioBarHelper`),
# les structures et les exercices. Mêmes services que la v1, donc mêmes
# chiffres. Lecture pure : rien n'est créé (la v1 crée la caisse absente, ici
# elle vaut zéro).
#
# Les liens mènent aux écrans v1 tant que leur écran v2 n'existe pas, avec le
# filtre de structure et l'exercice (que la v1 retient en session, comme ici).
class Administratio::HomeView
  EXPENSE_DATE = Administratio::OverviewController::EXPENSE_DATE
  REVENUE_DATE = Administratio::OverviewController::REVENUE_DATE
  HOME_V2 = "/app/administration".freeze
  TONES = { urgent: "urgent", a_faire: "a_faire", association: "association" }.freeze

  attr_reader :hub, :user, :structure, :year, :admin

  # `year` : l'exercice choisi (nil = tous les exercices) ; `period_key` : le
  # trimestre en cours (« 2026-T4 ») quand on le demande, comme `period` en v1.
  def initialize(hub:, user:, structure:, year:, period_key: nil, today: Date.current)
    @hub, @user, @structure, @year, @today = hub, user, structure, year, today
    @admin = hub.memberships.exists?(user_id: user.id, role: "admin")
    set_period(period_key)
  end

  def as_json(*)
    {
      context: context,
      bar: bar,
      period: period_json,
      indicators: indicators,
      empty: !data?,
      on_hold: data? ? on_hold : nil,
      to_process: data? ? to_process : nil,
      due_dates: data? ? due_dates : [],
      recent: data? ? recent : nil
    }
  end

  # La coquille seule (barre, structures, exercices), pour les autres écrans.
  def framed = { context: context, bar: bar }

  # Un écran de la lentille (v2 s'il est refait, v1 sinon), avec la structure
  # regardée et l'exercice : pour les liens que composent les autres vues.
  def link(path, **args) = v1(path, **args)

  # La plage de l'exercice choisi (nil : tous), la même règle que
  # `Administratio::FiscalYearScope#fiscal_year_period` : l'exercice propre de la
  # structure regardée quand il commence cette année-là, sinon l'année civile.
  def fiscal_year_period
    return nil unless year
    @fiscal_year_period ||= begin
      own = structure && hub.fiscal_years.where(structure_id: structure.id)
                               .where("EXTRACT(YEAR FROM starts_on) = ?", year).first
      own ? own.range : Date.new(year).all_year
    end
  end

  # Les années proposées, de la première activité à l'année en cours (comme
  # `fiscal_year_years`), avec leur statut (clôturée quand TOUS ses exercices le sont).
  def fiscal_years
    first = [
      hub.fiscal_years.minimum(:starts_on),
      hub.expenses.minimum(Arel.sql("COALESCE(invoice_date, created_at::date)")),
      hub.revenues.minimum(Arel.sql("COALESCE(date, created_at::date)")),
      hub.transactions.minimum(:date)
    ].compact.map(&:year)
    finish = [ @today.year, hub.fiscal_years.maximum(:starts_on)&.year, year ].compact.max
    start = [ first.min || finish, year || finish ].min
    statuses = fiscal_year_statuses
    (start..finish).to_a.reverse.map { |a| { year: a, closing: statuses[a] == "closed" } }
  end

  private

  attr_reader :today

  def set_period(key)
    @range = fiscal_year_period || today.all_year
    @shown_year = year || today.year
    @current_quarter = VatReturn::Quarter.of(today)
    @current_quarter = nil unless @range.cover?(today)
    @quarter = @current_quarter if @current_quarter && VatReturn::Quarter.from_key(key) == @current_quarter
    @range = @quarter.range if @quarter
  end

  def fiscal_year_statuses
    scope = hub.fiscal_years
    scope = scope.where(structure_id: structure.id) if structure
    scope.pluck(Arel.sql("EXTRACT(YEAR FROM starts_on)::int"), :status)
         .group_by(&:first)
         .transform_values { |l| l.all? { |_, s| s == "closed" } ? "closed" : "open" }
  end

  # ── Contexte et barre ────────────────────────────────────────────────────

  def context
    {
      structures: hub.structures.ordered.map { |s| { id: s.id, name: s.name } },
      structure: structure && { id: structure.id, name: structure.name },
      fiscal_year: year,
      fiscal_years: fiscal_years,
      admin: admin
    }
  end

  def bar
    groups = [
      [ :argent, [ [ :transactions, :administratio_transactions_path ],
                   [ :reconciliation, :administratio_reconciliation_path, :reconcile ],
                   [ :caisse, :administratio_cash_register_path ] ] ],
      [ :pieces, [ [ :expenses, :administratio_expenses_path, :to_pay ],
                   [ :revenues, :administratio_revenues_path ],
                   [ :sales_invoices, :administratio_sales_invoices_path ],
                   [ :suppliers, :administratio_suppliers_path ],
                   [ :peppol_invoices, :administratio_peppol_invoices_path, :peppol_a_traiter ],
                   [ :mileage_claims, :administratio_mileage_claims_path, :km_to_validate ] ] ],
      [ :comptoir, [ [ :products, :administratio_products_path ], [ :sales, :administratio_sales_path ] ] ],
      [ :association, [ [ :members, :administratio_members_path ],
                        [ :general_assemblies, :administratio_general_assemblies_path ],
                        [ :governance, :administratio_governance_path ],
                        [ :volunteers, :administratio_volunteers_path ] ] ],
      [ :rapports, [ [ :deadlines, :administratio_deadlines_path ],
                     [ :tva, :administratio_tva_path ],
                     [ :fiscal_years, :administratio_fiscal_years_path ],
                     [ :budgets, :administratio_budget_path ],
                     [ :subsidies, :administratio_subsidies_path ] ] ]
    ]
    counters = bar_counters
    {
      home: { key: "overview", label: t("barre.entrees.overview"),
                 url: structure ? "#{HOME_V2}?structure_id=#{structure.id}" : HOME_V2 },
      groups: groups.map do |key, entries|
        { key: key.to_s, label: t("barre.groupes.#{key}"),
          entries: entries.map do |entry, path, badge|
            n = badge && counters[badge].to_i
            { key: entry.to_s, label: t("barre.entrees.#{entry}"), url: v1(path), badge: n&.positive? ? n : nil }
          end }
      end,
      settings: [ { key: "structures", label: t("barre.entrees.structures"), url: v1(:administratio_structures_path) },
                  { key: "finance_categories", label: t("barre.entrees.finance_categories"), url: v1(:administratio_finance_categories_path) },
                  { key: "journal", label: t("barre.entrees.journal"), url: v1(:journal_v2) } ]
    }
  end

  # Les badges de la barre, comme `administratio_counters` (bornés à l'exercice,
  # la boîte Peppol étant une file sans exercice).
  def bar_counters
    period = fiscal_year_period
    km = MileageClaim.visible_to(user, hub).where(status: "submitted")
    km = km.where(created_at: period.first.beginning_of_day..period.last.end_of_day) if period
    queries = {
      reconcile: period ? hub.transactions.to_reconcile.where(date: period) : hub.transactions.to_reconcile,
      to_pay: hub.expenses.where(status: "ready_for_payment").for_period(period),
      km_to_validate: km,
      peppol_a_traiter: hub.billit_invoices.cost.pending
    }
    queries.transform_values { |rel| rel.unscope(:order).count }
  end

  def period_json
    {
      label: @quarter ? @quarter.label : t("accueil.periode.exercice", year: @shown_year),
      year: @shown_year,
      quarter: @current_quarter && { key: @current_quarter.key, label: t("accueil.periode.trimestre") },
      active: @quarter ? "trimestre" : "exercice"
    }
  end

  # ── Indicateurs ──────────────────────────────────────────────────────────

  def expenses = @expenses ||= by_structure(hub.expenses)
  def revenues = @revenues ||= by_structure(hub.revenues)
  def by_structure(scope) = structure ? scope.where(structure_id: structure.id) : scope

  def cash_register
    return @cash_register if defined?(@cash_register)
    target = structure || Structure.default_for(hub)
    @cash_register = hub.cash_accounts.cash_registers.find_by(structure_id: target&.id)
  end

  def data?
    return @data if defined?(@data)
    @data = expenses.exists? || revenues.exists? || (cash_register.present? && cash_register.transactions.exists?)
  end

  # `date_sql` est l'une des deux constantes de la v1 (jamais une saisie).
  def within(scope, date_sql, range) = scope.where(Arel.sql(date_sql).between(range.first..range.last))
  def sum(scope, date_sql, range) = within(scope, date_sql, range).sum(:total_incl_vat_cents)

  def indicators
    home = service
    revenues_list = sum(revenues, REVENUE_DATE, @range)
    expenses_list = sum(expenses, EXPENSE_DATE, @range)
    a_date = [ @range.last, today ].min
    before = (@range.first.prev_year)..(a_date.prev_year)
    up_to = @range.first..a_date
    r_series = home.monthly_series(revenues, REVENUE_DATE, @range)
    d_series = home.monthly_series(expenses, EXPENSE_DATE, @range)
    to = @range.last < today ? @range.last : nil
    {
      compared_year: @shown_year - 1,
      revenues: { cents: revenues_list, gap: gap(sum(revenues, REVENUE_DATE, up_to), sum(revenues, REVENUE_DATE, before)), series: r_series },
      expenses: { cents: expenses_list, gap: gap(sum(expenses, EXPENSE_DATE, up_to), sum(expenses, EXPENSE_DATE, before)), series: d_series },
      result: { cents: revenues_list - expenses_list,
                  shared_pot_cents: within(revenues, REVENUE_DATE, @range).contributions_cents.to_i,
                  series: r_series.zip(d_series).map { |r, d| r - d } },
      cash_register: {
        cents: cash_register ? (to ? cash_register.transactions.where(date: ..to).sum(:amount_cents) : cash_register.balance_cents) : 0,
        until: to&.iso8601,
        series: cash_register ? home.monthly_balance(cash_register, @range) : [],
        url: v1(:administratio_cash_register_path)
      }
    }
  end

  # Écart relatif en pour cent, arrondi ; nil sans base de comparaison.
  def gap(now, before)
    return nil unless before.positive?
    ((now - before) * 100.0 / before).round
  end

  def service
    @service ||= AdministratioHome.new(hub: hub, user: user, structure: structure, period: fiscal_year_period)
  end

  # ── L'argent en suspens ──────────────────────────────────────────────────

  def on_hold
    pending = OutstandingPayments.new(hub: hub, structure: structure, today: today)
    {
      to_pay: pending_block(pending.payables, :payables, v1(:administratio_expenses_path, status: "ready_for_payment")),
      to_collect: pending_block(pending.receivables, :receivables, v1(:administratio_revenues_path, status: "confirmed"))
    }
  end

  def pending_block(summary, key, url_list)
    {
      title: t("accueil.outstanding.#{key}.title"),
      empty: t("accueil.outstanding.#{key}.empty"),
      total_cents: summary.total_cents,
      number: summary.count,
      being_processed: summary.status_counts["processing"].to_i,
      overdue: summary.overdue_count,
      overdue_cents: summary.overdue_cents,
      url: url_list,
      other: summary.more,
      records: summary.shown.map do |item|
        {
          id: item.id,
          label: item.party || item.label || t("accueil.outstanding.#{key}.unnamed"),
          detail: item.party ? item.label : nil,
          being_processed: item.status == "processing",
          due_date: item.due_on.iso8601,
          days_overdue: item.overdue?(today) ? item.days_late(today) : nil,
          amount_cents: item.amount_cents,
          url: item.kind == :expense ? v2_expense(item.id) : v2_revenue(item.id)
        }
      end
    }
  end

  # ── À traiter et échéances ───────────────────────────────────────────────

  def to_process
    rows = service.to_process
    {
      total: service.to_process_total,
      rows: rows.map do |l|
        route, args = l.path_params
        {
          key: l.key.to_s,
          label: t("accueil.a_traiter.lignes.#{l.key}"),
          hint: l.hint && t("accueil.a_traiter.hints.#{l.hint.first}", **l.hint.last),
          tone: TONES.fetch(l.tone),
          number: l.count,
          amount_cents: l.amount_cents.to_i.positive? ? l.amount_cents.to_i : nil,
          url: row_url(route, args)
        }
      end
    }
  end

  def due_dates
    service.due_dates(today: today).map do |e|
      route, args = e.path
      {
        key: e.key.to_s,
        date: e.date.iso8601,
        title: e.key == :tva ? t("accueil.echeances.tva", quarter: e.title) : (e.title || t("accueil.echeances.ag")),
        detail: e.detail.presence,
        days: (e.date - today).to_i,
        url: row_url(route, args)
      }
    end
  end

  # ── Pièces récentes ──────────────────────────────────────────────────────

  def recent
    {
      revenues: {
        url: v1(:administratio_revenues_path),
        records: revenues.for_period(fiscal_year_period).recent.limit(5).map do |r|
          record(r, r.date, r.category, v2_revenue(r.id))
        end
      },
      expenses: {
        url: v1(:administratio_expenses_path),
        records: expenses.for_period(fiscal_year_period).recent.limit(5).map do |d|
          record(d, d.invoice_date, d.supplier, v2_expense(d.id))
        end
      }
    }
  end

  def record(p, date, detail, url)
    { id: p.id, label: p.name.presence, date: date&.iso8601, detail: detail.presence, amount_cents: p.total_incl_vat_cents.to_i, url: url }
  end

  # ── Outils ───────────────────────────────────────────────────────────────

  PATHS = Rails.application.routes.url_helpers

  # Un écran v1, avec la structure regardée et l'exercice choisi (la v1 le
  # retient en session : on y arrive sur le même exercice qu'ici).
  # Les écrans déjà refaits en React prennent la place de leur écran v1, avec
  # les mêmes paramètres.
  V2 = { administratio_expenses_path: "/app/administration/expenses", administratio_revenues_path: "/app/administration/revenues",
         administratio_suppliers_path: "/app/administration/suppliers", administratio_mileage_claims_path: "/app/administration/mileage",
         administratio_tva_path: "/app/administration/vat", administratio_cash_register_path: "/app/administration/cash",
         administratio_transactions_path: "/app/administration/transactions",
         administratio_reconciliation_path: "/app/administration/reconciliation",
         administratio_peppol_invoices_path: "/app/administration/peppol",
         administratio_sales_invoices_path: "/app/administration/invoices",
         administratio_invoice_emails_path: "/app/administration/invoice-templates",
         administratio_products_path: "/app/administration/products", administratio_sales_path: "/app/administration/sales",
         administratio_fiscal_years_path: "/app/administration/fiscal-years",
         administratio_members_path: "/app/administration/members",
         administratio_deadlines_path: "/app/administration/deadlines",
         administratio_volunteers_path: "/app/administration/volunteers",
         administratio_subsidies_path: "/app/administration/subsidies",
         administratio_budget_path: "/app/administration/budget",
         listing_administratio_tva_path: "/app/administration/vat/listing",
         administratio_general_assemblies_path: "/app/administration/assemblies",
         administratio_governance_path: "/app/administration/governance",
         administratio_structures_path: "/app/administration/structures",
         administratio_finance_categories_path: "/app/administration/categories",
         administratio_coda_imports_path: "/app/administration/coda",
         # Le journal des pièces n'a pas d'écran v1 : il naît en v2 (A24).
         journal_v2: "/app/administration/journal" }.freeze

  def v1(path, **args)
    chosen_year = year || Administratio::FiscalYearScope::ALL
    scope = structure ? { structure_id: structure.id } : {}
    return "#{V2[path]}?#{{ fiscal_year: chosen_year, **scope, **args }.to_query}" if V2.key?(path)
    PATHS.public_send(path, { exercice: chosen_year, **scope, **args })
  end

  # L'adresse d'une ligne « à traiter » ou d'une échéance. Un exercice précis
  # s'ouvre dans le tiroir de la liste des exercices, pas sur sa page v1.
  def row_url(route, args)
    return v1(:administratio_fiscal_years_path, record: args[:id]) if route == :fiscal_year
    v1(:"administratio_#{route}_path", **args)
  end

  # Une dépense s'ouvre dans le tiroir de la liste v2.
  def v2_expense(id) = v1(:administratio_expenses_path, record: id)
  # Une recette aussi.
  def v2_revenue(id) = v1(:administratio_revenues_path, record: id)

  def t(key, **args) = I18n.t("administratio.#{key}", **args)
end
