module Reports
  # Le volet financier du Reporting DE PROJET — mêmes conventions que le
  # rapport hub (FinanceQuery), écrites une fois ici :
  #   • **HT partout** (ISC-297) ;
  #   • **par projet = `ExpenseAllocation`**, jamais le miroir
  #     `expenses.project_id` (déprécié) — une dépense peut être ventilée sur
  #     plusieurs projets, seul SA part compte ici ;
  #   • cumul sur la VIE du projet (l'écran projet n'a pas d'exercice — le
  #     découpage par année vit dans le rapport hub).
  # Remplace `AccountingClient`, le stub du « satellite compta » qui
  # n'existera jamais (décision 2026-07-02 : Administratio absorbe la
  # comptabilité).
  class ProjectFinances
    def self.totals(project)
      {
        expenses_cents: ExpenseAllocation.joins(:expense)
                                         .where(expenses: { hub_id: project.hub_id }, project_id: project.id)
                                         .sum(:amount_cents),
        revenues_cents: RevenueAllocation.joins(:revenue)
                                         .where(revenues: { hub_id: project.hub_id }, project_id: project.id)
                                         .sum(:amount_cents)
      }
    end
  end
end
