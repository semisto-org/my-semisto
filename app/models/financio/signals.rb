# ISC-1542 — DES SIGNAUX CALCULÉS, PAS ÉCRITS À LA MAIN.
#
# Chaque signal est une règle sur les chiffres, relue à chaque affichage :
# présent quand la condition est vraie, absent sinon. Aucun ne décide rien à la
# place de l'équipe — ils disent où regarder, avec ce qu'on peut y faire.
module Financio
  class Signals
    LATE_AFTER_DAYS = 60

    Signal = Struct.new(:key, :level, :params, keyword_init: true)

    def initialize(scope, treasury: Treasury.new(scope), portfolio: DesignPortfolio.new(scope))
      @scope = scope
      @treasury = treasury
      @portfolio = portfolio
    end

    def all
      [ below_threshold, late_receivables, pending_quotes, missing_documents ].compact
    end

    # La projection passe sous le seuil de sécurité.
    def below_threshold
      threshold = @treasury.safety_threshold_cents
      low = @treasury.lowest_projected
      return nil unless threshold && low && low.end_cents < threshold
      Signal.new(key: :below_threshold, level: :watch,
                 params: { month: low.month, projected_cents: low.end_cents, threshold_cents: threshold,
                           planned_cents: low.planned_cents })
    end

    def late_receivables
      late = @treasury.late_receivables(LATE_AFTER_DAYS)
      return nil if late.empty?
      Signal.new(key: :late_receivables, level: :act,
                 params: { count: late.size, amount_cents: late.sum(&:amount_cents), items: late })
    end

    def pending_quotes
      quotes = @portfolio.pending_quotes
      return nil if quotes.empty?
      Signal.new(key: :pending_quotes, level: :follow,
                 params: { count: quotes.size, amount_cents: quotes.sum(&:subtotal_cents), quotes: quotes })
    end

    def missing_documents
      count = @scope.expenses_in(@scope.year_to_date).where.missing(:documents_attachments).count
      return nil if count.zero?
      Signal.new(key: :missing_documents, level: :follow, params: { count: count })
    end
  end
end
