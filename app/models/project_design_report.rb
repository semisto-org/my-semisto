# v2 : le reporting d'un projet de DESIGN (C2), ce que la v1 rend dans
# `reporting/_design_finances` sous l'onglet Reporting du projet : l'argent
# (offre acceptée, facturé, encaissé, contribution à Semisto, dépenses
# ventilées, ce que les prestations laissent à l'équipe) puis le temps
# (facturable, hors forfait, Semos ; par personne, par phase, par mois).
#
# Les chiffres sont ceux de `Financio::ProjectReport`, le même objet que
# l'écran v1 : rien n'est recalculé ici, on ne fait que les rendre lisibles par
# l'app React.
#
# La porte est celle de l'écran v1 : `Project.readable_in_hub`, cherchée dans
# l'un de MES hubs (la couche perso de la v2 n'a pas de hub courant), et
# seulement pour un projet de design. Les deux gestes de l'écran (le montant du
# devis, « Projet interne ») sont offerts aux mêmes personnes que la v1, celles
# qui ont accès au projet (`Project.accessible_to`) ; ils passent par
# `PATCH /api/v1/projects/{id}`, dont la garde est celle de
# `Projects::DesignsController`.
class ProjectDesignReport
  def self.find(user, id)
    project = Project.where(hub_id: user.memberships.select(:hub_id)).find_by(id: id)
    return nil unless project&.design?

    Project.readable_in_hub(user, project.hub).find_by(id: project.id)
  end

  attr_reader :project, :report

  def initialize(user, project)
    @user = user
    @project = project
    @report = Financio::ProjectReport.new(project)
  end

  def as_json(*)
    {
      project: {
        id: project.id, name: project.name, hub_id: project.hub_id,
        internal: project.design_internal?,
        can_write: Project.accessible_to(@user, project.hub).exists?(id: project.id),
        entered_quote_cents: project.design_quote_cents
      },
      money: money,
      time: time
    }
  end

  private

  def money
    r = report
    {
      offer: offer(r.budget),
      quote_cents: r.quote_cents,
      invoice_cents: r.invoiced_cents,
      collected_cents: r.received_cents,
      attached_revenues: r.revenues_linked?,
      revenues_count: r.revenues_linked? ? r.revenues.count : 0,
      contribution_cents: r.contribution_cents,
      contribution_rate: r.contribution_rate&.round(1),
      prestations_cents: r.services_cents,
      alert: alert(r.loss_alert),
      expenses_cents: r.expenses_cents,
      expenses: r.allocations.map { |a| expense(a) },
      base_margin_cents: r.margin_base_cents,
      margin_cents: r.margin_cents
    }
  end

  # L'offre acceptée (`AcceptedBudget`) : celle du Designer (avec son lien),
  # le devis My Semisto, ou le montant saisi à la main.
  def offer(budget)
    return nil unless budget

    {
      source: budget.source.to_s,
      cents: budget.cents,
      version: budget.version,
      accepted_on: budget.accepted_on&.iso8601,
      url: budget.designer? && budget.url.to_s.match?(%r{\Ahttps?://}) ? budget.url : nil,
      min_hours: budget.hours_min&.to_f,
      max_hours: budget.hours_max&.to_f
    }
  end

  def alert(status)
    return nil unless status

    { level: status.level, percentage: status.percent, expenses_cents: status.expenses_cents, quote_cents: status.quote_cents }
  end

  def expense(allocation)
    e = allocation.expense
    {
      id: allocation.id,
      name: e.name.presence || e.supplier.presence,
      supplier: e.supplier_contact&.display_name || e.supplier.presence,
      date: e.invoice_date&.iso8601,
      note: allocation.note.presence,
      amount_cents: allocation.amount_cents
    }
  end

  def time
    r = report
    {
      hours: breakdown(r.split),
      planned_share: r.planned_share&.round,
      per_hour_cents: r.per_hour_cents,
      reference_rate_cents: r.reference_rate_cents,
      beyond_package_value_cents: r.beyond_value_cents,
      by_person: r.by_person.map { breakdown(_1) },
      by_phase: r.by_phase.map { breakdown(_1) },
      by_month: r.by_month.map { |s| breakdown(s).merge(label: s.label.strftime("%Y-%m")) }
    }
  end

  def breakdown(split)
    {
      label: split.label,
      billable: split.billable.round(2),
      beyond_package: split.beyond.round(2),
      semos: split.semos.round(2),
      total: split.total.round(2)
    }
  end
end
