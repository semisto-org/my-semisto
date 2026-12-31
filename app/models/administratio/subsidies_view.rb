# v2 : les SUBSIDES d'Administratif en React (`/app/administration/subsidies`),
# tels que l'écran v1 `Administratio::SubsidiesController` les compose : les
# subsides d'UNE structure (accordé, reçu, à recevoir, justifié, à justifier,
# l'échéance du rapport), et la fiche d'un subside pour le tiroir avec ses
# tranches (recettes reliées), ses dépenses justifiées et les pièces qu'on
# peut encore y relier. Tout le calcul vit dans `Subsidy`. Lecture pure.
class Administratio::SubsidiesView
  TABLE = "subsidies".freeze
  AMOUNTS = %w[granted received to_receive justified to_justify].freeze

  attr_reader :hub, :user, :structure

  def initialize(hub:, user:, structure:)
    @hub, @user, @structure = hub, user, structure
  end

  def subsidies
    @subsidies ||= hub.subsidies.where(structure: structure).includes(:funder, :revenues, :expenses, :project, :pole).ordered.to_a
  end

  def as_json(*)
    granted = subsidies.select(&:granted?)
    {
      subtitle: I18n.t("administratio.subsidies.subtitle", structure: structure.name),
      in_progress: {
        granted_cents: granted.sum(&:granted_cents), received_cents: granted.sum(&:received_cents), to_receive_cents: granted.sum(&:to_receive_cents)
      },
      columns: Administratio::ExpensesView.columns_json(Administratio::TableColumns.for(user, TABLE), TABLE),
      rows: subsidies.map { |s| self.class.row(s) },
      totals: AMOUNTS.to_h { |m| [ "#{m}_cents", subsidies.sum(&:"#{m}_cents") ] }.merge("number" => subsidies.size),
      options: options,
      empty: subsidies.empty? ? t("empty") : nil,
      help: t("kpi_hint")
    }
  end

  # Une rangée du tableau (aussi rendue seule après l'édition d'une cellule).
  def self.row(s)
    {
      id: s.id, title: s.title, funder: s.funder_label, reference: s.reference.presence,
      project: s.project && { id: s.project.id, name: s.project.name }, pole: s.pole&.label,
      status: { key: s.status, label: status(s.status) },
      granted_cents: s.granted_cents, received_cents: s.received_cents, to_receive_cents: s.to_receive_cents,
      justified_cents: s.justified_cents, to_justify_cents: s.to_justify_cents,
      decided_on: s.decided_on&.iso8601, report_due_on: s.report_due_on&.iso8601, report: report(s)
    }
  end

  # La fiche du tiroir : les chiffres, les faits, les pièces reliées et
  # celles qu'on peut y relier (`Subsidy#candidate_revenues`, `#candidate_expenses`).
  def self.record_sheet(s)
    tranches = s.revenues.order(Arel.sql("COALESCE(date, created_at::date)")).to_a
    expenses = s.expenses.order(Arel.sql("COALESCE(invoice_date, created_at::date)")).to_a
    row(s).merge(
      structure: { id: s.structure.id, name: s.structure.name },
      funder_id: s.funder_id, funder_name: s.funder_name.presence, project_id: s.project_id, pole_id: s.pole_id,
      announced_cents: s.announced_cents,
      period_starts_on: s.period_starts_on&.iso8601, period_ends_on: s.period_ends_on&.iso8601, reported_on: s.reported_on&.iso8601,
      notes: s.notes.presence,
      installments: tranches.map { |r| chunk(r) },
      expenses: expenses.map { |e| expense(e) },
      candidates: { installments: s.candidate_revenues.map { |r| chunk(r) }, expenses: s.candidate_expenses.map { |e| expense(e) } }
    )
  end

  def self.chunk(r)
    { id: r.id, name: r.name.presence || r.piece_reference, reference: r.piece_reference, date: (r.date || r.created_at.to_date).iso8601,
      amount_cents: r.total_incl_vat_cents.to_i, received: r.received?, subsidies_section: r.legal_rubric == "subsides", category: r.category.presence }
  end

  def self.expense(e)
    { id: e.id, name: e.name.presence || e.piece_reference, reference: e.piece_reference, date: (e.invoice_date || e.created_at.to_date).iso8601,
      amount_cents: e.amount_excl_vat_cents.to_i, category: e.category.presence }
  end

  # L'échéance du rapport de justification (v1 `_report`) : done, late, soon, later, ou nil.
  def self.report(s)
    state = s.report_state or return nil
    { state: state.to_s, label: I18n.t("administratio.subsidies.report.#{state}",
                                      due: (I18n.l(s.report_due_on) if s.report_due_on), done: (I18n.l(s.reported_on) if s.reported_on)) }
  end

  def self.status(key) = I18n.t("administratio.subsidies.statuses.#{key}")

  private

  # Les listes du formulaire et des cellules : structures, états, pôles. Le
  # pouvoir subsidiant et le projet se cherchent (`/my/administration/contacts`, `/projects`).
  def options
    {
      structures: hub.structures.ordered.map { |s| { id: s.id, name: s.name } },
      statuses: Subsidy::STATUSES.map { |c| { key: c, label: self.class.status(c) } },
      poles: hub.poles.order(:position, :label).map { |p| { key: p.id.to_s, label: p.label } }
    }
  end

  def t(key, **args) = I18n.t("administratio.subsidies.#{key}", **args)
end
