# v2 : la liste des RECETTES d'Administratif en React
# (`/app/administration/revenues`), telle que l'écran v1
# `Administratio::RevenuesController#index` la compose : les mêmes filtres
# (statut, recherche, trimestre de l'exercice, pôle ou « sans pôle », projet
# ventilé, montant TTC, « sans justificatif », structure), les mêmes comptes par
# onglet, les mêmes totaux sur tout le filtre, et les colonnes choisies par la
# personne (`Administratio::TableColumns`, table « revenues »). Lecture pure.
#
# Le patron est celui des Dépenses (`Administratio::ExpensesView`), dont la
# rangée partage les briques : justificatif (une recette d'origine interne n'en
# attend pas), comptes rapprochés, montants retapés.
class Administratio::RevenuesView
  CAP = Administratio::ExpensesView::CAP
  class_attribute :cap, default: CAP
  TABS = %w[confirmed draft received].freeze
  TABLE = "revenues".freeze
  D = Administratio::ExpensesView

  attr_reader :hub, :user, :structure, :year, :params

  def initialize(hub:, user:, structure:, year:, params:)
    @hub, @user, @structure, @year, @params = hub, user, structure, year, params
  end

  def as_json(*)
    rows = filter.recent.includes(:pole, :contact, :lines, allocations: :project)
                   .with_attached_documents.limit(cap).to_a
    reconciled = D.reconciliations(rows)
    closings = D.closings(hub)
    total = filter.count
    {
      filters: filters_json,
      tabs: tabs,
      columns: D.columns_json(Administratio::TableColumns.for(user, TABLE), TABLE),
      rows: rows.map { |r| self.class.row(r, *reconciled.fetch(r.id, [ 0, [] ]), closings) },
      total: total,
      cap: cap,
      truncated: total > cap,
      totals: { amount_excl_vat: filter.sum(:amount_excl_vat_cents), total_incl_vat: filter.sum(:total_incl_vat_cents) },
      none: !hub.revenues.exists?,
      links: { news_item: Administratio::ReactLinks.new_revenue }
    }
  end

  private

  # ── Filtres (ceux de la v1, mêmes noms de paramètres) ────────────────────

  def status = Revenue::STATUSES.include?(params[:status]) ? params[:status] : nil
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
      ids = RevenueAllocation.where(revenue_id: hub.revenues.select(:id)).distinct.select(:project_id)
      hub.projects.where(id: ids).order(:name).to_a
    end
  end

  def project = @project ||= projects.find { |p| p.id.to_s == params[:project_id].to_s }

  def bounds
    @bounds ||= begin
      min, max = D.cents(params[:amount_min]), D.cents(params[:amount_max])
      min, max = max, min if min && max && min > max
      [ min, max ]
    end
  end

  # Tout sauf le statut et la bascule : les onglets et la bascule comptent dedans.
  # Une recette porte UN pôle (`pole_id`), là où une dépense en porte plusieurs.
  def base_without_toggle
    @base_without_toggle ||= begin
      s = hub.revenues.search(request_query).for_period(fiscal_year_period).for_period(quarter&.range)
      s = s.where(structure_id: structure.id) if structure
      s = s.where(pole_id: pole.id) if pole
      s = s.where(pole_id: nil) if without_pole?
      min, max = bounds
      s = s.where(total_incl_vat_cents: min..max) if min || max
      s = s.where(id: RevenueAllocation.where(project_id: project.id).select(:revenue_id)) if project
      s
    end
  end

  def base = @base ||= receipt_missing? ? base_without_toggle.without_receipt : base_without_toggle
  def filter = @filter ||= base.with_status(status)

  def tabs
    accounts = base.group(:status).count
    [ { key: nil, label: I18n.t("administratio.liste.tous"), number: accounts.values.sum } ] +
      TABS.map { |s| { key: s, label: I18n.t("administratio.revenues.onglets.#{s}"), number: accounts[s].to_i } }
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

  public

  # ── Une rangée ───────────────────────────────────────────────────────────

  # La rangée d'UNE recette, telle que l'édition en ligne la rend.
  def self.single_row(r) = row(r, *D.reconciliations([ r ]).fetch(r.id, [ 0, [] ]))

  # Le client : le contact lié, dont la fiche (v1 « fournisseur ») s'ouvre.
  def self.client(r) = r.contact && { name: r.contact.display_name.to_s, url: Administratio::ReactLinks.supplier(contact_id: r.contact.id) }

  def self.pole(r) = r.pole && { id: r.pole.id, name: r.pole.label, color: H.pole_color_of(r.pole) }

  def self.row(r, reconciliations, accounts, closings = nil)
    {
      id: r.id,
      date: r.date&.iso8601,
      number: r.numbered? ? r.piece_reference : nil,
      allocation: r.allocations.any?,
      pole: pole(r),
      amount_excl_vat: r.amount_excl_vat_cents.to_i,
      category: r.category.presence,
      name: r.name.presence,
      client: client(r),
      species: r.cash?,
      project: r.allocations.filter_map { |a| a.project&.name },
      vat_rate: H.vat_rate_cell(r),
      multi_rate: r.multi_rate?,
      status: { key: r.status, label: H.revenue_status_badge(r.status).last },
      received_at: r.received_at&.iso8601,
      payment_method: I18n.t("administratio.revenues.payment_label.#{r.payment_method}", default: r.payment_method.to_s),
      record: D.receipt(r),
      reconciliations: reconciliations,
      accounts: accounts.map { |c| D.account(c) },
      total_incl_vat: r.total_incl_vat_cents.to_i,
      closing: D.closing(r, closings),
      # #388 — la part reversée au fonctionnement, sous le TTC.
      contribution: r.contribution_cents.to_i.positive? ? r.contribution_cents.to_i : nil,
      # Les valeurs brutes que les cellules éditables rouvrent.
      field_values: {
        name: r.name.to_s,
        category: r.category.to_s,
        date: r.date&.iso8601,
        received_at: r.received_at&.iso8601,
        contact_id: r.contact_id&.to_s,
        pole_id: r.pole_id&.to_s,
        project_id: r.allocations.size == 1 ? r.allocations.first.project_id.to_s : nil,
        several_projects: r.allocations.size > 1,
        amount_excl_vat: D.input(r.amount_excl_vat_cents),
        total_incl_vat: D.input(r.total_incl_vat_cents),
        vat_rate: r.vat_rate.to_s,
        status: r.status.to_s,
        payment_method: r.payment_method.to_s
      }
    }
  end

  PATHS = Rails.application.routes.url_helpers
  H = ApplicationController.helpers
end
