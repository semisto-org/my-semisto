# ISC-1534 / ISC-1535 — LE REPORTING D'UN PROJET DE DESIGN : l'argent, puis
# le temps, pour toute l'équipe du projet.
#
# Il vit dans l'OUTIL Reporting du projet (pas dans la lentille) : il suit donc
# l'accès du projet, sans droit Finances, comme le bilan d'une formation suit
# l'accès de la sienne (`Academio::ActivityFinancialReport`). Un coordinateur
# doit savoir, dans sa fonction, ce que SON projet coûte et rapporte.
module Financio
  class ProjectReport
    Split = Struct.new(:label, :billable, :beyond, :semos, keyword_init: true) do
      def total = billable + beyond + semos
    end

    attr_reader :project

    def initialize(project)
      @project = project
    end

    def hub = project.hub
    def scope = @scope ||= Scope.new(hub: hub)

    # ── L'argent ───────────────────────────────────────────────────────────

    # Le budget accepté : l'offre du Designer ou le devis de Terranova, le plus
    # récent des deux (`AcceptedBudget`).
    def budget = defined?(@budget) ? @budget : (@budget = AcceptedBudget.for_projects([ project.id ])[project.id])
    def quote_cents = budget&.cents

    # Recettes par VENTILATION (2026-09-28, ISC-1505) : une facture partagée
    # entre deux chantiers ne compte ici que pour la part HT affectée au projet.
    def revenue_allocations
      RevenueAllocation.joins(:revenue).where(project_id: project.id,
                                              revenues: { hub_id: hub.id, status: Scope::REALIZED_REVENUE_STATUSES })
    end

    def revenues = hub.revenues.where(id: revenue_allocations.select(:revenue_id)).recent

    def loaded_revenue_allocations = @loaded_revenue_allocations ||= revenue_allocations.includes(revenue: :allocations).to_a

    # Le facturé : la part ventilée sur le projet, plus la contribution ASBL
    # quand la facture l'a laissée à côté des prestations (2026-10-24 —
    # Bois-Joli-Est : 5 000 € facturés, 4 250 € de prestations ventilées).
    def invoiced_cents = @invoiced_cents ||= loaded_revenue_allocations.sum(&:invoiced_cents)
    def received_cents = @received_cents ||= loaded_revenue_allocations.select { _1.revenue.status == "received" }.sum(&:invoiced_cents)
    def revenues_linked? = invoiced_cents.positive?

    # La contribution au fonctionnement de l'ASBL portée par ces recettes : le
    # montant SAISI sur chaque recette (#388), jamais un taux supposé — le taux
    # affiché se déduit du facturé. C'est ce que le projet APPORTE à Semisto,
    # qu'il soit rentable ou non.
    def contribution_cents = @contribution_cents ||= loaded_revenue_allocations.sum(&:contribution_cents)
    def contributed? = contribution_cents.positive?

    # Le taux se lit sur les PRESTATIONS (2026-10-24, Michael) : 15 % de
    # contribution, c'est 15 % du montant des prestations, pas du total.
    def contribution_rate
      return nil unless revenues_linked? && contributed? && services_cents.positive?
      contribution_cents * 100.0 / services_cents
    end

    # Ce que paient les clients pour les prestations : le facturé moins la
    # contribution, qui ne rémunère pas l'équipe.
    def services_cents = invoiced_cents - contribution_cents

    def allocations
      ExpenseAllocation.joins(:expense).where(expenses: { hub_id: hub.id }, project_id: project.id)
                       .includes(:expense).order("expenses.invoice_date DESC NULLS LAST")
    end

    def expenses_cents = allocations.sum(:amount_cents)

    # « Ce que le projet laisse » à l'équipe : les prestations (sur le devis
    # s'il y en a un accepté, sinon sur le facturé), moins les dépenses. La
    # contribution à l'ASBL n'en fait pas partie : elle se lit à côté. nil
    # quand il n'y a ni devis ni recette — et l'écran dit alors « recettes non
    # rattachées », jamais une perte.
    def margin_base_cents
      return nil unless quote_cents || revenues_linked?
      (quote_cents || invoiced_cents) - contribution_cents
    end

    def margin_cents = margin_base_cents && margin_base_cents - expenses_cents

    # 2026-10-24 — un projet en cours qui glisse vers une perte (DesignLossAlert).
    def loss_alert = DesignLossAlert.status(project, quote_cents: quote_cents, expenses_cents: expenses_cents)

    # ── Le temps ───────────────────────────────────────────────────────────

    def timesheets = @timesheets ||= Scope.timesheets_for(hub, project_ids: [ project.id ]).includes(:user).to_a

    def split = @split ||= split_of(timesheets, label: nil)
    def hours = split.total

    # Les heures prévues à l'offre du Designer, face à toutes celles passées.
    def planned_share
      return nil unless budget&.planned_hours? && hours.positive?
      hours * 100.0 / budget.hours_max
    end

    def per_hour_cents
      return nil unless margin_cents && hours.positive?
      (margin_cents / hours).round
    end

    def reference_rate_cents = Settings.reference_hourly_rate_cents(hub)

    # La valeur des heures hors forfait, SEULEMENT si l'équipe a fixé un taux
    # de référence (ISC-1536) : sans lui, on ne valorise rien.
    def beyond_value_cents
      return nil unless reference_rate_cents
      (split.beyond * reference_rate_cents).round
    end

    def by_person
      timesheets.group_by(&:user).map { |user, rows| split_of(rows, label: user&.full_name) }.sort_by { -_1.total }
    end

    def by_phase
      timesheets.group_by { _1.phase.to_s.strip.presence }
                .map { |phase, rows| split_of(rows, label: phase) }
                .sort_by { -_1.total }
    end

    def by_month
      timesheets.group_by { _1.worked_on.beginning_of_month }.sort.map { |month, rows| split_of(rows, label: month) }
    end

    private

    def split_of(rows, label:)
      Split.new(
        label: label,
        billable: rows.select { _1.billable && !_1.beyond_package }.sum { _1.hours.to_f },
        beyond: rows.select { _1.billable && _1.beyond_package }.sum { _1.hours.to_f },
        semos: rows.reject(&:billable).sum { _1.hours.to_f }
      )
    end
  end
end
