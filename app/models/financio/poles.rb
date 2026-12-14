# ISC-1529 → ISC-1531 — « QUI FAIT VIVRE QUOI » : la contribution de chaque
# pôle, puis ce qui vient d'ailleurs, puis ce que tout le monde partage.
#
# LA CASCADE retombe exactement sur le résultat de la période, et c'est ce que
# son test vérifie : Σ contributions des pôles + recettes hors pôle − frais
# communs = recettes − dépenses. Une cascade qui ne retombe pas sur ses pieds
# est une cascade qui ment.
#
# Les conventions sont celles de `Reports::FinanceQuery`, reprises et non
# réinventées : une dépense rattachée à plusieurs pôles est partagée à PARTS
# ÉGALES (la jointure `expense_poles` ne porte pas de montant) ; une recette a
# un pôle ou n'en a pas. Ce qui n'a pas de pôle ne disparaît pas : les recettes
# vont « hors pôle », les dépenses aux « frais communs », et l'écran affiche à
# côté la part que ça représente (`Financio::Coverage`).
module Financio
  class Poles
    Card = Struct.new(:pole, :revenues_cents, :direct_expenses_cents, :billable_hours, :semos_hours, keyword_init: true) do
      def contribution_cents = revenues_cents - direct_expenses_cents
      def hours = billable_hours + semos_hours
      def contribution_per_hour_cents = hours.positive? ? (contribution_cents / hours).round : nil
    end

    Step = Struct.new(:kind, :label, :pole, :cents, keyword_init: true)

    attr_reader :scope, :range

    def initialize(scope, range: scope.year_to_date)
      @scope = scope
      @range = range
    end

    def cards
      @cards ||= begin
        revenues = scope.revenues_in(range).where.not(pole_id: nil).group(:pole_id).sum(:amount_excl_vat_cents)
        expenses = direct_expenses_by_pole
        hours = hours_by_pole
        scope.hub.poles.where(enabled: true).order(:position).filter_map do |pole|
          h = hours[pole.id] || { billable: 0.0, semos: 0.0 }
          card = Card.new(pole: pole, revenues_cents: revenues[pole.id].to_i, direct_expenses_cents: expenses[pole.id].to_i,
                          billable_hours: h[:billable], semos_hours: h[:semos])
          card if card.revenues_cents.positive? || card.direct_expenses_cents.positive? || card.hours.positive?
        end
      end
    end

    def revenues_without_pole_cents = scope.revenues_in(range).where(pole_id: nil).sum(:amount_excl_vat_cents)

    def common_expenses = scope.expenses_in(range).where.missing(:expense_poles)
    def common_expenses_cents = common_expenses.sum(:amount_excl_vat_cents)

    # ISC-1531 — les frais communs, par catégorie (« Non classé » compris).
    def common_lines
      common_expenses.group(:category).sum(:amount_excl_vat_cents)
                     .each_with_object(Hash.new(0)) { |(c, v), acc| acc[c.to_s.strip.presence || Ledger::UNCLASSIFIED] += v }
                     .sort_by { -_2 }
    end

    def result_cents = scope.revenues_in(range).sum(:amount_excl_vat_cents) - scope.expenses_in(range).sum(:amount_excl_vat_cents)

    # ISC-1529 — la cascade, dans l'ordre de lecture.
    def steps
      cards.map { |c| Step.new(kind: :pole, label: c.pole.label, pole: c.pole, cents: c.contribution_cents) } +
        [ Step.new(kind: :outside, cents: revenues_without_pole_cents),
          Step.new(kind: :common, cents: -common_expenses_cents) ]
    end

    # Le partage à parts égales laisse des centimes d'arrondi (100 € sur 3 pôles
    # font 33,33 × 3) : ils restent dans la contribution, et la cascade n'est
    # vérifiée qu'à l'euro près. Écrit ici plutôt que caché dans un `round`.
    def steps_total_cents = steps.sum(&:cents)

    def coverage = @coverage ||= Coverage.new(scope, range)

    # « D'où vient ce chiffre ? » — les pièces derrière une carte de pôle. Une
    # dépense rattachée à plusieurs pôles compte pour sa PART (le montant divisé
    # par le nombre de pôles), exactement comme dans `direct_expenses_by_pole`.
    def revenues_of(pole) = scope.revenues_in(range).where(pole_id: pole.id).order(amount_excl_vat_cents: :desc)
    def revenues_without_pole = scope.revenues_in(range).where(pole_id: nil).order(amount_excl_vat_cents: :desc)

    def direct_expenses_of(pole)
      # Un sous-select et non un `joins` filtré : `includes` chargerait alors
      # les seuls liens vers CE pôle, et une dépense partagée se croirait seule.
      scope.expenses_in(range).where(id: ExpensePole.where(pole_id: pole.id).select(:expense_id))
           .includes(:expense_poles).map do |expense|
        shared = expense.expense_poles.size
        [ expense, expense.amount_excl_vat_cents.to_i / shared, shared ]
      end.sort_by { |_, share, _| -share }
    end

    private

    def direct_expenses_by_pole
      acc = Hash.new(0)
      scope.expenses_in(range).joins(:expense_poles).includes(:expense_poles).distinct.find_each do |expense|
        ids = expense.expense_poles.map(&:pole_id)
        share = expense.amount_excl_vat_cents.to_i / ids.size
        ids.each { acc[_1] += share }
      end
      acc
    end

    def hours_by_pole
      scope.timesheets.where(worked_on: range)
           .joins("INNER JOIN projects ON projects.id = recordings.bucket_id AND recordings.bucket_type = 'Project'")
           .where.not(projects: { pole_id: nil })
           .group("projects.pole_id", :billable).sum(:hours)
           .each_with_object({}) do |((pole_id, billable), hours), acc|
             acc[pole_id] ||= { billable: 0.0, semos: 0.0 }
             acc[pole_id][billable ? :billable : :semos] += hours.to_f
           end
    end
  end
end
