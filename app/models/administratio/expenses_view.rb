# v2 : la liste des DÉPENSES d'Administratif en React
# (`/app/administration/expenses`), telle que l'écran v1
# `Administratio::ExpensesController#index` la compose : les mêmes filtres
# (statut, recherche, trimestre de l'exercice, pôle ou « sans pôle », projet
# ventilé, montant, « sans justificatif », structure), les mêmes comptes par
# onglet, les mêmes totaux sur tout le filtre, et les colonnes choisies par la
# personne (`Administratio::TableColumns`). Lecture pure.
#
# Plus de pagination, comme en v1, mais un plafond : au-delà de PLAFOND lignes,
# la liste s'arrête et le dit (les totaux, eux, portent sur tout le filtre).
class Administratio::ExpensesView
  CAP = 5_000
  # Réglable pour les tests ; PLAFOND en production.
  class_attribute :cap, default: CAP
  TABS = %w[ready_for_payment processing planned paid].freeze
  TABLE = "expenses".freeze

  attr_reader :hub, :user, :structure, :year, :params

  def initialize(hub:, user:, structure:, year:, params:)
    @hub, @user, @structure, @year, @params = hub, user, structure, year, params
  end

  # Un montant saisi en euros (« 1 234,56 », « 12.345,67 », « 99.5 ») en cents,
  # nil s'il ne se lit pas. Une virgule présente est la décimale : les points
  # sont alors des séparateurs de milliers.
  def self.cents(text) = EnteredAmount.cents(text)

  def as_json(*)
    rows = filter.recent.includes(:poles, :lines, :supplier_contact, allocations: :project)
                   .with_attached_documents.limit(cap).to_a
    reconciled = self.class.reconciliations(rows)
    closings = self.class.closings(hub)
    total = filter.count
    {
      filters: filters_json,
      tabs: tabs,
      columns: columns_json,
      rows: rows.map { |e| self.class.row(e, *reconciled.fetch(e.id, [ 0, [] ]), closings) },
      total: total,
      cap: cap,
      truncated: total > cap,
      totals: { amount_excl_vat: filter.sum(:amount_excl_vat_cents), total_incl_vat: filter.sum(:total_incl_vat_cents) },
      none: !hub.expenses.exists?,
      peppol_a_traiter: hub.billit_invoices.cost.pending.count,
      links: { news_item: Administratio::ReactLinks.new_expense, peppol: "/app/administration/peppol" }
    }
  end

  # La préférence de colonnes, telle que le menu la montre.
  def self.columns_json(columns, table)
    {
      table: table,
      order: columns.all,
      hidden: columns.hidden,
      required: columns.required,
      default: columns.default?,
      labels: columns.all.index_with do |c|
        shared = I18n.t("administratio.liste.colonnes.noms.#{c}", default: c.humanize)
        I18n.t("administratio.liste.colonnes.tables.#{table}.#{c}", default: shared)
      end
    }
  end

  private

  def columns_json = self.class.columns_json(Administratio::TableColumns.for(user, TABLE), TABLE)

  # ── Filtres (ceux de la v1, mêmes noms de paramètres) ────────────────────

  def status = Expense::STATUSES.include?(params[:status]) ? params[:status] : nil
  def request_query = params[:q].to_s.strip.presence
  def fiscal_year_period = @fiscal_year_period ||= Administratio::HomeView.new(hub: hub, user: user, structure: structure, year: year).fiscal_year_period
  def quarters = @quarters ||= VatReturn.quarters_for(hub).select { |q| fiscal_year_period.nil? || fiscal_year_period.cover?(q.range.first) }
  def quarter = @quarter ||= quarters.detect { |q| q == VatReturn::Quarter.from_key(params[:quarter]) }
  def poles = @poles ||= hub.poles.where(enabled: true).order(:position).to_a
  def pole = @pole ||= poles.find { |p| p.id.to_s == params[:pole_id].to_s }
  def without_pole? = params[:pole_id] == "none"
  def receipt_missing? = params[:receipt] == "missing"

  def projects
    @projects ||= begin
      ids = ExpenseAllocation.where(expense_id: hub.expenses.select(:id)).distinct.select(:project_id)
      hub.projects.where(id: ids).order(:name).to_a
    end
  end

  def project = @project ||= projects.find { |p| p.id.to_s == params[:project_id].to_s }

  def bounds
    @bounds ||= begin
      min, max = self.class.cents(params[:amount_min]), self.class.cents(params[:amount_max])
      min, max = max, min if min && max && min > max
      [ min, max ]
    end
  end

  # Tout sauf le statut et la bascule : les onglets et la bascule comptent dedans.
  def base_without_toggle
    @base_without_toggle ||= begin
      s = hub.expenses.search(request_query).for_period(fiscal_year_period).for_period(quarter&.range)
      s = s.where(structure_id: structure.id) if structure
      s = s.where(id: ExpensePole.where(pole_id: pole.id).select(:expense_id)) if pole
      s = s.where.missing(:expense_poles) if without_pole?
      min, max = bounds
      s = s.where(total_incl_vat_cents: min..max) if min || max
      s = s.where(id: ExpenseAllocation.where(project_id: project.id).select(:expense_id)) if project
      s
    end
  end

  def base = @base ||= receipt_missing? ? base_without_toggle.without_receipt : base_without_toggle
  def filter = @filter ||= base.with_status(status)

  def tabs
    accounts = base.group(:status).count
    [ { key: nil, label: I18n.t("administratio.liste.tous"), number: accounts.values.sum } ] +
      TABS.map { |s| { key: s, label: I18n.t("administratio.expenses.onglets.#{s}"), number: accounts[s].to_i } }
  end

  def filters_json
    min, max = bounds
    {
      status: status,
      q: request_query,
      quarter: quarter&.key,
      pole_id: without_pole? ? "none" : pole&.id&.to_s,
      project_id: project&.id&.to_s,
      project: project && { key: project.id.to_s, label: project.name },
      min_amount: min,
      max_amount: max,
      receipt: receipt_missing? ? "missing" : nil,
      without_receipt: base_without_toggle.without_receipt.count,
      active: [ request_query, quarter, pole, without_pole? || nil, project, min, max, receipt_missing? || nil ].any?,
      options: {
        quarters: quarters.map { |q| { key: q.key, label: q.label } },
        poles: poles.map { |p| { key: p.id.to_s, label: p.label } } + [ { key: "none", label: I18n.t("administratio.liste.sans_pole") } ],
        # Le filtre « Projet ventilé » se cherche (`/my/administration/projects?allocated=…`) :
        # l'écran ne reçoit que s'il a lieu d'être et le projet retenu.
        allocated_projects: projects.any?
      }
    }
  end

  # ── Une rangée ───────────────────────────────────────────────────────────

  # La rangée d'UNE pièce, telle que l'édition en ligne la rend.
  def self.single_row(e) = row(e, *reconciliations([ e ]).fetch(e.id, [ 0, [] ]))

  # Les exercices clôturés du hub, lus une fois pour toute la liste (la règle de
  # `FiscalYearGuarded#closed_fiscal_year`, sans une requête par rangée).
  def self.closings(hub) = FiscalYear.closed.where(structure_id: hub.structures.select(:id)).to_a

  # Le verrou d'une pièce d'un exercice clôturé : l'exercice (« 2025 ») et les
  # champs qui y restent libres (v1 `_cellule_editable` : l'infobulle « Exercice X
  # clôturé » et `FISCAL_FREE_ATTRIBUTES`). nil : la pièce n'est pas figée.
  def self.closing(record, closings = nil)
    date = record.fiscal_date
    year = if closings.nil? then record.closed_fiscal_year
    elsif date then closings.find { |y| y.structure_id == record.fiscal_structure_id && y.range.cover?(date) }
    end
    year && { fiscal_year: year.label, free: record.class::FISCAL_FREE_ATTRIBUTES }
  end

  # Par pièce (dépenses ou recettes) : [nombre de mouvements rapprochés, comptes
  # de ces mouvements] (v1 `reconciled_counts_for` / `reconciled_accounts_for`).
  def self.reconciliations(records)
    return {} if records.empty?
    transactions = Transaction.where(reconciled_document_type: records.first.class.polymorphic_name, reconciled_document_id: records.map(&:id))
                            .pluck(:reconciled_document_id, :cash_account_id)
    accounts = CashAccount.where(id: transactions.map(&:last).uniq).index_by(&:id)
    transactions.group_by(&:first).transform_values do |pairs|
      [ pairs.size, pairs.map(&:last).uniq.filter_map { |id| accounts[id] }.sort_by(&:id) ]
    end
  end

  # Le logo d'un compte de trésorerie (v1 `account_logo`) : une clé connue
  # (stripe, triodos, caisse…) que l'écran dessine, sinon des lettres sur un fond.
  def self.account(c)
    key = H.account_logo_key(c)
    logo = AdministratioHelper::ACCOUNT_LOGOS[key] || {}
    letters = logo[:letters] || (key ? nil : c.name.to_s.scan(/[[:alnum:]]+/).first(2).map { |m| m[0] }.join.upcase.presence || "?")
    { id: c.id, name: c.name.to_s, logo: key || "initiales", background: logo[:background], letters: letters }
  end

  def self.row(e, reconciliations, accounts, closings = nil)
    who = e.supplier.presence || e.supplier_contact&.display_name
    {
      id: e.id,
      date: e.invoice_date&.iso8601,
      number: e.numbered? ? e.piece_reference : nil,
      allocation: e.allocations.any?,
      supplier: who && {
        name: who,
        url: Administratio::ReactLinks.supplier(contact_id: e.supplier_contact&.id, name: who)
      },
      species: e.cash?,
      name: e.name.presence,
      category: e.category.presence,
      poles: e.poles.sort_by(&:position).map { |p| { id: p.id, name: p.label, color: H.pole_color_of(p) } },
      project: e.allocations.filter_map { |a| a.project&.name },
      amount_excl_vat: e.amount_excl_vat_cents.to_i,
      vat_rate: H.vat_rate_cell(e),
      multi_rate: e.multi_rate?,
      status: { key: e.status, label: H.expense_status_badge(e.status).last },
      payment_date: e.payment_date&.iso8601,
      payment_type: I18n.t("administratio.expenses.payment_label.#{e.payment_type}", default: e.payment_type.to_s),
      record: receipt(e),
      reconciliations: reconciliations,
      accounts: accounts.map { |c| account(c) },
      total_incl_vat: e.total_incl_vat_cents.to_i,
      closing: closing(e, closings),
      # Les valeurs brutes que les cellules éditables rouvrent.
      field_values: {
        name: e.name.to_s,
        category: e.category.to_s,
        invoice_date: e.invoice_date&.iso8601,
        payment_date: e.payment_date&.iso8601,
        supplier_contact_id: e.supplier_contact_id&.to_s,
        pole_ids: e.poles.map { |p| p.id.to_s },
        project_id: e.allocations.size == 1 ? e.allocations.first.project_id.to_s : nil,
        several_projects: e.allocations.size > 1,
        amount_excl_vat: input(e.amount_excl_vat_cents),
        total_incl_vat: input(e.total_incl_vat_cents),
        vat_rate: e.vat_rate.to_s,
        status: e.status.to_s,
        payment_type: e.payment_type.to_s
      }
    }
  end

  def self.input(cents) = cents.nil? ? "" : format("%.2f", cents / 100.0).tr(".", ",")

  def self.receipt(e)
    docs = e.documents.attachments
    if docs.any?
      { state: "present", number: docs.size, url: PATHS.rails_blob_path(docs.first, disposition: "inline", only_path: true) }
    elsif e.receipt_required?
      { state: "manquant", number: 0, url: nil }
    elsif e.try(:origine_interne).present?
      { state: "interne", number: 0, url: nil, title: I18n.t("administratio.liste.justificatif.interne_titre.#{e.origine_interne}") }
    else
      { state: "attendu", number: 0, url: nil }
    end
  end

  PATHS = Rails.application.routes.url_helpers
  H = ApplicationController.helpers
end
