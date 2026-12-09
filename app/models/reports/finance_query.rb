module Reports
  # ISC-39b — rapport financier global, par pôle et par projet, **branché sur les
  # vraies écritures Administratio**. C'est ce qui fait disparaître le stub compta
  # de l'écran Rapports (SEQUENCING 8.3).
  #
  # Trois règles de lecture, toutes conséquences de décisions déjà prises ailleurs :
  #
  #   • **HT partout.** Les ventilations par projet sont en HT (ISC-297) ; mélanger
  #     TTC et HT rendrait les totaux incomparables.
  #   • **Par projet = `ExpenseAllocation`**, jamais le miroir `expenses.project_id`
  #     (déprécié) — une dépense peut être ventilée sur plusieurs projets.
  #   • **Par pôle = répartition à parts égales** entre les pôles rattachés
  #     (`expense_poles`, source de vérité multi-pôles depuis #386). La jointure ne
  #     porte pas de montant : compter la dépense entière dans chaque pôle
  #     double-compterait, et la somme des pôles ne vaudrait plus le total global.
  #     L'écran annonce cette convention plutôt que de la cacher.
  class FinanceQuery
    Line = Struct.new(:label, :expenses_cents, :revenues_cents, :project_id, keyword_init: true) do
      def balance_cents = revenues_cents - expenses_cents
    end

    def initialize(hub:, from:, to:)
      @hub = hub
      @from = from
      @to = to
    end

    def expenses = @expenses ||= @hub.expenses.where(invoice_date: @from..@to)

    def revenues = @revenues ||= @hub.revenues.where(date: @from..@to)

    def total_expenses_cents = expenses.sum(:amount_excl_vat_cents)
    def total_revenues_cents = revenues.sum(:amount_excl_vat_cents)
    def balance_cents = total_revenues_cents - total_expenses_cents

    # Dépenses non rattachées à un pôle : le rapport les montre au lieu de les
    # laisser disparaître entre les lignes (un total qui ne se recompose pas est
    # un rapport qui ment).
    def unallocated_expenses_cents
      expenses.where.missing(:expense_poles).sum(:amount_excl_vat_cents)
    end

    def by_pole
      exp = Hash.new(0)
      expenses.includes(:expense_poles).find_each do |expense|
        pole_ids = expense.expense_poles.map(&:pole_id)
        next if pole_ids.empty?
        share = expense.amount_excl_vat_cents.to_i / pole_ids.size
        pole_ids.each { |id| exp[id] += share }
      end

      rev = revenues.where.not(pole_id: nil).group(:pole_id).sum(:amount_excl_vat_cents)

      poles = @hub.poles.where(id: (exp.keys + rev.keys).uniq).index_by(&:id)
      poles.values.sort_by(&:position).map do |pole|
        Line.new(label: pole.label, expenses_cents: exp[pole.id], revenues_cents: rev[pole.id] || 0)
      end
    end

    def by_project
      exp = ExpenseAllocation.joins(:expense)
                             .where(expenses: { hub_id: @hub.id, invoice_date: @from..@to })
                             .group(:project_id).sum(:amount_cents)
      # Recettes par VENTILATION (2026-09-28), comme les dépenses : la part HT
      # affectée à chaque projet, pas le total de la pièce.
      rev = RevenueAllocation.where(revenue_id: revenues.select(:id)).group(:project_id).sum(:amount_cents)

      projects = @hub.projects.where(id: (exp.keys + rev.keys).uniq).index_by(&:id)
      projects.values.sort_by(&:name).map do |project|
        Line.new(label: project.name, expenses_cents: exp[project.id] || 0, revenues_cents: rev[project.id] || 0, project_id: project.id)
      end
    end
  end
end
