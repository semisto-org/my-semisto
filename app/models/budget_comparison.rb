# Administratio — BUDGET CONTRE RÉALISÉ (audit comptable 2026-10-20, priorité 6).
# Pour chaque ligne du budget : ce qui était prévu, ce qui a eu lieu, l'écart en
# euros et en %. Le réalisé se lit dans les pièces par `Financio::Scope` (les
# trois conventions y sont écrites : une dépense `planned` ou une recette `draft`
# n'a pas encore eu lieu, la date d'une pièce est sa date de facture, HTVA).
#
# Le rapprochement se fait par pôle et par catégorie, sans tenir compte de la
# casse ni des espaces :
#   1. une ligne avec catégorie prend le réalisé de SA catégorie dans SON pôle ;
#   2. une ligne sans catégorie (« le reste du pôle ») prend ce qui reste du pôle ;
#   3. ce qu'aucune ligne n'a pris est « hors budget », et l'écran le montre :
#      une dépense imprévue se voit au lieu de se fondre dans un total.
#
# Une dépense ventilée sur plusieurs pôles se partage à parts égales, comme dans
# le projet de budget de Finances (`Financio::UnitCosts#budget_lines`).
class BudgetComparison
  Key = Data.define(:kind, :pole_id, :category)
  Actual = Struct.new(:label, :cents)
  Row = Struct.new(:kind, :pole, :category, :line, :budget_cents, :actual_cents, keyword_init: true) do
    def variance_cents = actual_cents - budget_cents
    def ratio = budget_cents.positive? ? actual_cents.to_f / budget_cents : nil
    def unbudgeted? = line.nil?

    # Une dépense au-delà du budget, une recette en deçà : défavorable.
    def unfavorable?
      kind == "expense" ? variance_cents.positive? : variance_cents.negative?
    end
  end

  def self.normalize(category) = category.to_s.squish.downcase.presence

  # Le réalisé d'une structure sur une période : { Key => Actual }.
  def self.actuals(hub, structure, range)
    scope = Financio::Scope.new(hub: hub, structure: structure)
    acc = Hash.new { |h, k| h[k] = Actual.new(nil, 0) }
    add = lambda do |kind, pole_id, category, cents|
      actual = acc[Key.new(kind: kind, pole_id: pole_id, category: normalize(category))]
      actual.label ||= category.to_s.squish.presence
      actual.cents += cents
    end
    scope.revenues_in(range).group(:pole_id, :category).sum(:amount_excl_vat_cents).each do |(pole_id, category), cents|
      add.call("revenue", pole_id, category, cents.to_i)
    end
    scope.expenses_in(range).includes(:expense_poles).find_each do |expense|
      ids = expense.expense_poles.map(&:pole_id).presence || [ nil ]
      ids.each { |pole_id| add.call("expense", pole_id, expense.category, expense.amount_excl_vat_cents.to_i / ids.size) }
    end
    acc.reject { |_, actual| actual.cents.zero? }
  end

  attr_reader :budget, :today

  def initialize(budget, today: Date.current)
    @budget = budget
    @today = today
  end

  # La part de l'année écoulée (0 avant, 1 après) : un réalisé à 40 % fin
  # octobre ne se lit pas comme un réalisé à 40 % fin mars.
  def elapsed
    range = budget.range
    return 0.0 if today < range.first
    return 1.0 if today > range.last
    (today - range.first + 1).to_f / (range.last - range.first + 1)
  end

  def rows = @rows ||= build_rows
  def revenue_rows = rows.select { |r| r.kind == "revenue" }
  def expense_rows = rows.select { |r| r.kind == "expense" }
  def unbudgeted_rows = rows.select(&:unbudgeted?)

  def total(kind, field) = rows.select { |r| r.kind == kind }.sum(&field)
  def budget_result_cents = total("revenue", :budget_cents) - total("expense", :budget_cents)
  def actual_result_cents = total("revenue", :actual_cents) - total("expense", :actual_cents)

  private

  def actuals = @actuals ||= self.class.actuals(budget.hub, budget.structure, budget.range)

  def build_rows
    left = actuals.transform_values(&:dup)
    poles = budget.hub.poles.index_by(&:id)
    lines = budget.lines.to_a
    taken = {}
    # 1. Les lignes qui nomment une catégorie.
    lines.select(&:category).each do |line|
      taken[line.id] = left.delete(line.key)&.cents.to_i
    end
    # 2. Les lignes « le reste du pôle ».
    lines.reject(&:category).each do |line|
      keys = left.keys.select { |k| k.kind == line.kind && k.pole_id == line.pole_id }
      taken[line.id] = keys.sum { |k| left.delete(k).cents }
    end
    budgeted = lines.map do |line|
      Row.new(kind: line.kind, pole: line.pole, category: line.category, line: line,
              budget_cents: line.amount_cents, actual_cents: taken[line.id].to_i)
    end
    # 3. Hors budget.
    unbudgeted = left.map do |key, actual|
      Row.new(kind: key.kind, pole: poles[key.pole_id], category: actual.label, line: nil,
              budget_cents: 0, actual_cents: actual.cents)
    end.sort_by { |r| -r.actual_cents }
    budgeted + unbudgeted
  end
end
