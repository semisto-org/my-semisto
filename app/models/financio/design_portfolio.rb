# ISC-1532 / ISC-1533 — LE PORTEFEUILLE DU DESIGN LAB : chaque projet de
# design, de son devis à son encaissement, et le temps qu'il a demandé.
#
# CE QUE L'ÉCRAN NE FAIT PAS : afficher une perte qui n'en est pas une. En prod
# le 23/09/2026, aucune des recettes n'était rattachée à un projet de design —
# les factures existaient, pas le lien. Un projet sans recette liée n'est donc
# pas « à −3 100 € » : il est « recettes non rattachées », et son résultat par
# heure ne se calcule que sur le DEVIS s'il en a un.
module Financio
  class DesignPortfolio
    EARLY_PHASES = %w[reception offer].freeze

    Row = Struct.new(:project, :quote_cents, :invoiced_cents, :received_cents, :expenses_cents,
                     :billable_hours, :beyond_hours, :semos_hours, keyword_init: true) do
      def hours = billable_hours + beyond_hours + semos_hours
      def early? = DesignPortfolio::EARLY_PHASES.include?(project.design_phase.to_s)
      def revenues_linked? = invoiced_cents.positive?

      # Ce que le projet rémunère par heure passée, Semos compris : la base est
      # le devis accepté, à défaut ce qui a été facturé. nil quand il n'y a ni
      # l'un ni l'autre, ou pas d'heures, ou que le projet est trop jeune.
      def per_hour_cents
        return nil if early? || hours.zero?
        base = quote_cents || (invoiced_cents if revenues_linked?)
        return nil unless base
        ((base - expenses_cents) / hours).round
      end

      def semos_ratio = hours.positive? ? semos_hours / hours : nil

      def completed? = project.design_completed?

      # 2026-10-28 (Michael) : un projet interne (Jardins d'ici, Beauvechain)
      # n'a pas de client facturé : il ne se juge pas comme un chantier client.
      def internal? = project.design_internal?

      # 2026-10-24 — « À surveiller » / « En perte » pour un projet en cours.
      def loss_alert = DesignLossAlert.status(project, quote_cents: quote_cents, expenses_cents: expenses_cents)

      # 2026-10-24 (Michael) — le bénéfice net d'un projet TERMINÉ : ce qui a
      # été facturé (part HT ventilée), moins les dépenses ventilées. Le temps
      # de l'équipe n'est PAS déduit : choix de Michael, le graphique montre ce
      # que le projet laisse.
      def net_cents = invoiced_cents - expenses_cents
    end

    attr_reader :scope

    def initialize(scope)
      @scope = scope
    end

    def projects
      @projects ||= scope.hub.projects.where(kind: "design").where(design_outcome: [ nil, "" ]).to_a
    end

    def rows
      @rows ||= begin
        ids = projects.map(&:id)
        quotes = AcceptedBudget.for_projects(ids).transform_values(&:cents)
        # Recettes par VENTILATION (2026-09-28, ISC-1505) : la part HT affectée
        # au projet, pas le total de la pièce — comme les dépenses.
        invoiced = allocated_revenue(ids, Scope::REALIZED_REVENUE_STATUSES)
        received = allocated_revenue(ids, "received")
        expenses = ExpenseAllocation.joins(:expense).where(expenses: { hub_id: scope.hub.id }, project_id: ids).group(:project_id).sum(:amount_cents)
        hours = self.class.hours_by_project(scope, ids)
        projects.map do |project|
          h = hours[project.id]
          Row.new(project: project, quote_cents: quotes[project.id], invoiced_cents: invoiced[project.id].to_i,
                  received_cents: received[project.id].to_i, expenses_cents: expenses[project.id].to_i,
                  billable_hours: h[:billable], beyond_hours: h[:beyond], semos_hours: h[:semos])
        end.select { |r| r.hours.positive? || r.quote_cents || r.invoiced_cents.positive? || r.expenses_cents.positive? }
           .sort_by { -_1.hours }
      end
    end

    # 2026-10-23 (Michael) — l'écran analyse d'abord les projets qui ont des
    # recettes : réalisés ou en cours. Les autres se sont presque tous arrêtés
    # à l'offre ; leur temps compte, mais à part, sans jugement par heure.
    #
    # 2026-10-28 (Michael) : les projets INTERNES (`design_kind` « interne »)
    # sortent des deux listes, des KPI et du graphique : ils ont leur section.
    def client_rows = rows.reject(&:internal?)
    def internal_rows = rows.select(&:internal?)
    def with_revenue_rows = client_rows.select(&:revenues_linked?)
    def without_revenue_rows = client_rows.reject(&:revenues_linked?)

    # Les projets terminés qui ont des recettes, du plus au moins rentable. Un
    # projet terminé sans recette rattachée n'y figure pas : ce serait une
    # perte inventée (voir l'en-tête), il est compté à part.
    def completed_rows = with_revenue_rows.select(&:completed?)
    def completed_without_revenue_count = without_revenue_rows.count(&:completed?)

    def net_rows = completed_rows.sort_by { -_1.net_cents }

    def totals(subset = rows)
      {
        quote_cents: subset.sum { _1.quote_cents.to_i },
        invoiced_cents: subset.sum(&:invoiced_cents),
        received_cents: subset.sum(&:received_cents),
        expenses_cents: subset.sum(&:expenses_cents),
        billable_hours: subset.sum { _1.billable_hours + _1.beyond_hours },
        semos_hours: subset.sum(&:semos_hours)
      }
    end

    def without_linked_revenue_count = without_revenue_rows.size

    def allocated_revenue(ids, statuses)
      RevenueAllocation.where(project_id: ids, revenue_id: scope.all_revenues.where(status: statuses).select(:id))
                       .group(:project_id).sum(:amount_cents)
    end

    # ISC-1533 — les devis envoyés qui attendent une réponse.
    def pending_quotes
      Quote.joins(:recording)
           .where(recordings: { status: "active", bucket_id: projects.map(&:id) })
           .where(status: "sent")
           .includes(recording: :bucket)
           .sort_by { _1.sent_on || _1.created_at.to_date }
    end

    # Heures par projet, découpées facturables / hors forfait / Semos.
    def self.hours_by_project(scope, ids)
      scope.timesheets(project_ids: ids)
           .group("recordings.bucket_id", :billable, :beyond_package).sum(:hours)
           .each_with_object(Hash.new { |h, k| h[k] = { billable: 0.0, beyond: 0.0, semos: 0.0 } }) do |((pid, billable, beyond), hours), acc|
             key = !billable ? :semos : (beyond ? :beyond : :billable)
             acc[pid][key] += hours.to_f
           end
    end
  end
end
