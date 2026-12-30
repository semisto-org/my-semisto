# v2 (A22) : le BUDGET ANNUEL d'une structure pour l'écran React
# `/app/administration/budget`, jumeau de la vue v1 `administratio/budgets/show` :
# les années qu'on peut budgéter, le budget de l'année (ou rien, avec les deux
# façons de le créer), prévu contre réalisé ligne par ligne (`BudgetComparison`),
# l'approbation par l'AG, les notes, et ce que la personne peut y faire.
#
# Les gestes sont ceux de la v1 : les lignes, les notes et le pré-remplissage
# pour toute la lentille tant que le budget est un brouillon ; l'approbation et
# son retrait pour les admins du hub.
class Administratio::BudgetVue
  CHEMINS = Rails.application.routes.url_helpers

  attr_reader :hub, :structure, :budget, :admin

  def initialize(hub:, structure:, budget:, admin:, today: Date.current)
    @hub, @structure, @budget, @admin, @today = hub, structure, budget, admin, today
  end

  def as_json(*)
    {
      structure: { id: structure.id, nom: structure.name },
      annee: budget.year,
      annees: Budget.years_for(structure, today: @today),
      admin: admin,
      budget: budget.persisted? ? budget_json : nil,
      vide: budget.persisted? ? nil : vide
    }
  end

  private

  def t(key, **) = I18n.t("administratio.budgets.#{key}", **)

  def precedente = budget.year - 1

  def euros(cents) = ActiveSupport::NumberHelper.number_to_currency(cents / 100.0, unit: "€", separator: ",", delimiter: " ", format: "%n %u")

  def vide
    { titre: t("empty_title", year: budget.year), aide: t("empty_hint", previous: precedente),
      preremplir: t("prefill", previous: precedente), page_blanche: t("blank") }
  end

  def modifiable = budget.draft?

  def budget_json
    cmp = budget.comparison(today: @today)
    {
      id: budget.id,
      statut: { cle: budget.status, libelle: budget.approved? ? "Approuvé" : "Brouillon" },
      bandeau: budget.approved? ? approuve : { titre: t("draft_banner"), effet: nil },
      ecoule_pourcent: (cmp.elapsed * 100).round,
      ecoule: t("elapsed", percent: (cmp.elapsed * 100).round),
      indicateurs: indicateurs(cmp),
      sections: %w[revenue expense].map { |direction| section(cmp, direction) },
      notes: budget.notes.to_s,
      aide_rapprochement: t("matching_hint"),
      gestes: { lignes: modifiable, notes: modifiable, preremplir: modifiable,
                approuver: admin && modifiable, retirer: admin && budget.approved? },
      confirmations: { preremplir: t("refill_confirm", previous: precedente), retirer: t("withdraw_confirm") },
      preremplir: t("refill", previous: precedente),
      approbation: approbation,
      poles: hub.poles.order(:position, :label).map { |p| { cle: p.id.to_s, libelle: p.label } },
      categories: { revenue: FinanceCategory.labels_for(hub, :revenue), expense: FinanceCategory.labels_for(hub, :expense) }
    }
  end

  def approuve
    { titre: t("approved_banner", assembly: libelle_assemblee(budget.approved_by_assembly)), effet: t("approved_effect") }
  end

  def libelle_assemblee(assembly)
    assembly.display_title || I18n.t("administratio.governance.assembly_of", date: I18n.l(assembly.held_on))
  end

  def approbation
    assemblies = hub.general_assemblies.where(structure: structure).reverse_chronological
    {
      aide: t("approval_hint"),
      assemblee: budget.approved_by_assembly && { cle: budget.approved_by_assembly_id.to_s, libelle: libelle_assemblee(budget.approved_by_assembly) },
      assemblees: assemblies.map { |a| { cle: a.id.to_s, libelle: libelle_assemblee(a) } },
      nouvelle_assemblee: Administratio::LiensReact.assemblee_neuve(structure_id: structure&.id),
      admins_seulement: admin ? nil : t("admins_approve")
    }
  end

  def indicateurs(cmp)
    [
      { cle: "revenues", libelle: t("kpi.revenues"), realise_cents: cmp.total("revenue", :actual_cents), budget_cents: cmp.total("revenue", :budget_cents) },
      { cle: "expenses", libelle: t("kpi.expenses"), realise_cents: cmp.total("expense", :actual_cents), budget_cents: cmp.total("expense", :budget_cents) },
      { cle: "result", libelle: t("kpi.result"), realise_cents: cmp.actual_result_cents, budget_cents: cmp.budget_result_cents }
    ]
  end

  def section(cmp, direction)
    rows = direction == "revenue" ? cmp.revenue_rows : cmp.expense_rows
    planned, performed = cmp.total(direction, :budget_cents), cmp.total(direction, :actual_cents)
    { cle: direction, libelle: t("section.#{direction}"),
      lignes: rows.each_with_index.map { |r, i| rangee(r, i) },
      total: { budget_cents: planned, realise_cents: performed, ecart_cents: performed - planned } }
  end

  def rangee(row, index)
    {
      cle: row.line ? "ligne-#{row.line.id}" : "hors-#{row.kind}-#{index}",
      ligne_id: row.line&.id,
      sens: row.kind,
      pole: row.pole ? { cle: row.pole.id.to_s, libelle: row.pole.label } : nil,
      pole_libelle: row.pole&.label || t("no_pole"),
      categorie: row.category,
      categorie_libelle: row.category || t(row.unbudgeted? ? "no_category" : "rest_of_pole"),
      hors_budget: row.unbudgeted?,
      budget_cents: row.budget_cents,
      realise_cents: row.actual_cents,
      ecart_cents: row.variance_cents,
      defavorable: !row.variance_cents.zero? && row.unfavorable?,
      pourcent: row.ratio && (row.ratio * 100).round,
      # Une rangée hors budget se budgète au réalisé arrondi à l'euro, comme en v1.
      budgeter_cents: row.unbudgeted? ? (row.actual_cents / 100.0).round * 100 : nil,
      confirmation_retrait: row.line && t("remove_confirm", label: row.category || t("rest_of_pole"),
                                         amount: euros(row.budget_cents))
    }
  end
end
