# ISC-1517 → ISC-1520 — « EN BREF » : ce que l'écran d'accueil de la lentille
# montre, hors trésorerie (qui vit dans `Financio::Treasury`).
#
# Le résultat se lit en HT, à la date des pièces, et se compare à la MÊME
# période de l'année d'avant — jamais à l'année entière, qui ferait passer
# chaque mois de septembre pour une catastrophe.
module Financio
  class Overview
    Bar = Struct.new(:month, :revenues_cents, :expenses_cents, keyword_init: true)
    Move = Struct.new(:date, :amount_cents, :label, keyword_init: true)

    MOVES_SHOWN = 5

    attr_reader :scope

    def initialize(scope)
      @scope = scope
    end

    def revenues_cents(range = scope.year_to_date) = scope.revenues_in(range).sum(:amount_excl_vat_cents)
    def expenses_cents(range = scope.year_to_date) = scope.expenses_in(range).sum(:amount_excl_vat_cents)
    def result_cents(range = scope.year_to_date) = revenues_cents(range) - expenses_cents(range)
    def last_year_result_cents = result_cents(scope.same_period_last_year)

    # ISC-1519 — une paire de barres par mois de l'année en cours.
    def bars
      range = scope.year_to_date
      rev = scope.revenues_in(range).group(Arel.sql("date_trunc('month', #{Scope::REVENUE_DATE})::date")).sum(:amount_excl_vat_cents)
      exp = scope.expenses_in(range).group(Arel.sql("date_trunc('month', #{Scope::EXPENSE_DATE})::date")).sum(:amount_excl_vat_cents)
      (1..scope.today.month).map do |m|
        month = Date.new(scope.today.year, m, 1)
        Bar.new(month: month, revenues_cents: rev[month].to_i, expenses_cents: exp[month].to_i)
      end
    end

    # ISC-1519 — « ce qui a bougé » : les plus gros mouvements réels du DERNIER
    # mois qui en a (pas forcément le mois courant : si les relevés s'arrêtent
    # en juillet, montrer un septembre vide ne dirait rien).
    def moves_month
      @moves_month ||= scope.real_transactions.maximum(:date)&.beginning_of_month
    end

    def moves
      return [] unless moves_month
      scope.real_transactions
           .where(date: moves_month..moves_month.end_of_month)
           .includes(:reconciled_document)
           .order(Arel.sql("ABS(transactions.amount_cents) DESC"))
           .limit(MOVES_SHOWN)
           .map { |t| Move.new(date: t.date, amount_cents: t.amount_cents, label: move_label(t)) }
    end

    # ISC-1520 — « Peut-on se fier à ces chiffres ? »
    def reconciled_ratio
      candidates = scope.transactions.where(source: "manual").where.not(status: "ignored")
      total = candidates.count
      return nil if total.zero?
      candidates.where.not(reconciled_document_id: nil).count.to_f / total
    end

    def expenses_without_document_count
      scope.expenses_in(scope.year_to_date).where.missing(:documents_attachments).count
    end

    def expenses_without_pole_ratio
      coverage.expenses_without_pole_ratio
    end

    def coverage = @coverage ||= Coverage.new(scope, scope.year_to_date)

    private

    # Le libellé qui parle : la pièce rapprochée si elle existe, sinon la
    # contrepartie, sinon le début de la communication bancaire.
    def move_label(transaction)
      doc = transaction.reconciled_document
      return doc.name if doc.respond_to?(:name) && doc.name.present?
      transaction.counterpart.presence || transaction.memo.to_s.truncate(80).presence || transaction.category.to_s
    end
  end
end
