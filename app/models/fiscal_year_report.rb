# Administratio — le BILAN d'un exercice (audit comptable 2026-10-20, priorité
# 2) : ce que l'écran « Exercices » montre, ce que la clôture fige.
#
#   • le résultat : recettes et dépenses ENTRÉES DANS LES COMPTES (numérotées)
#     datées de l'exercice — hors TVA pour une structure assujettie, TVA
#     comprise pour une structure en franchise (la TVA y est une charge) ;
#   • la trésorerie : par compte, solde d'ouverture, entrées, sorties, solde de
#     clôture (le solde n'est jamais stocké, il se recompte) ;
#   • les dettes et créances à la date de clôture : pièces de l'exercice ou
#     d'avant qui n'étaient pas encore payées (encaissées) à cette date ;
#   • les contrôles avant clôture, BLOQUANTS ou simples avertissements.
#
# Lecture seule : rien n'est écrit ici. `to_snapshot` est la forme figée,
# en JSON, que `FiscalYear#close!` range dans `closing`.
class FiscalYearReport
  EXPENSE_DATE = "COALESCE(expenses.invoice_date, expenses.created_at::date)".freeze
  REVENUE_DATE = "COALESCE(revenues.date, revenues.created_at::date)".freeze
  ITEMS_LIMIT = 50

  Check = Data.define(:key, :level, :count, :items) do
    def blocking? = level == :blocking
  end
  Account = Data.define(:id, :name, :kind, :opening_cents, :in_cents, :out_cents) do
    def closing_cents = opening_cents + in_cents + out_cents
  end

  attr_reader :fiscal_year, :structure

  def initialize(fiscal_year)
    @fiscal_year = fiscal_year
    @structure = fiscal_year.structure
  end

  # La date de la première PIÈCE de la structure (à défaut, de son premier
  # mouvement). Un report de solde daté de la veille ne crée pas d'exercice vide
  # qu'il faudrait clôturer avant le premier vrai.
  def self.first_activity_on(structure)
    records = [ structure.expenses.minimum(Arel.sql(EXPENSE_DATE)), structure.revenues.minimum(Arel.sql(REVENUE_DATE)) ].compact.min
    records || Transaction.joins(:cash_account).where(cash_accounts: { structure_id: structure.id }).minimum(:date)
  end

  def starts_on = fiscal_year.starts_on
  def ends_on = fiscal_year.ends_on

  # « htva » (assujettie) ou « ttc » (franchise) : la base du résultat.
  def basis = structure.franchise? ? "ttc" : "htva"

  # ── Pièces de l'exercice ──────────────────────────────────────────────────
  def expenses = structure.expenses.where("#{EXPENSE_DATE} BETWEEN ? AND ?", starts_on, ends_on)
  def revenues = structure.revenues.where("#{REVENUE_DATE} BETWEEN ? AND ?", starts_on, ends_on)
  def registered_expenses = expenses.where.not(status: "planned")
  def registered_revenues = revenues.where.not(status: "draft")
  def transactions = Transaction.joins(:cash_account).where(cash_accounts: { structure_id: structure.id }).where(date: starts_on..ends_on)

  def revenues_cents = @revenues_cents ||= registered_revenues.sum(amount_column)
  def expenses_cents = @expenses_cents ||= registered_expenses.sum(amount_column)
  def result_cents = revenues_cents - expenses_cents
  def revenues_vat_cents = @revenues_vat_cents ||= registered_revenues.sum(:vat_cents)
  def expenses_vat_cents = @expenses_vat_cents ||= registered_expenses.sum(:vat_cents)

  # [{ "category", "cents" }], de la plus grosse à la plus petite (une liste et
  # non un objet : jsonb ne garde pas l'ordre des clés).
  def revenues_by_category = by_category(registered_revenues)
  def expenses_by_category = by_category(registered_expenses)

  def records
    @records ||= {
      "expenses" => record_span(registered_expenses, "expense"),
      "revenues" => record_span(registered_revenues, "revenue")
    }
  end

  # ── Trésorerie ────────────────────────────────────────────────────────────
  def accounts
    @accounts ||= structure.cash_accounts.ordered.map do |account|
      before = account.transactions.where(date: ...starts_on).sum(:amount_cents)
      during = account.transactions.where(date: starts_on..ends_on)
      Account.new(account.id, account.name, account.kind, before,
                  during.credits.sum(:amount_cents), during.debits.sum(:amount_cents))
    end
  end

  def treasury_opening_cents = accounts.sum(&:opening_cents)
  def treasury_closing_cents = accounts.sum(&:closing_cents)

  # ── Dettes et créances à la date de clôture ───────────────────────────────
  def debts
    structure.expenses.where.not(status: "planned").where("#{EXPENSE_DATE} <= ?", ends_on)
             .where("expenses.status <> 'paid' OR expenses.payment_date > ?", ends_on)
  end

  def receivables
    structure.revenues.where.not(status: "draft").where("#{REVENUE_DATE} <= ?", ends_on)
             .where("revenues.status <> 'received' OR revenues.received_at > ?", ends_on)
  end

  def debts_cents = @debts_cents ||= debts.sum(:total_incl_vat_cents)
  def receivables_cents = @receivables_cents ||= receivables.sum(:total_incl_vat_cents)

  # ── États légaux (priorité 3) ─────────────────────────────────────────────
  # L'état des recettes et dépenses au modèle légal : { rubrique => cents },
  # toutes les rubriques présentes, dans l'ordre du modèle.
  def legal_expenses
    sums = registered_expenses.group(:expense_type).sum(amount_column)
    Expense::LEGAL_RUBRICS.index_with { |rubric| sums.sum { |type, cents| Expense.legal_rubric_for(type) == rubric ? cents : 0 } }
  end

  def legal_revenues
    sums = registered_revenues.group(:legal_rubric).sum(amount_column)
    Revenue::LEGAL_RUBRICS.index_with { |rubric| sums.fetch(rubric, 0) }
  end

  # L'état du patrimoine à la date de clôture : ce que les comptes savent
  # (liquidités, créances, dettes fournisseurs et envers les membres), le reste
  # saisi dans l'annexe de l'exercice. Montants TVA comprise : c'est l'argent.
  AVOIRS = %w[immeubles_propres autres_immeubles machines mobilier_materiel_roulant stocks
              creances placements liquidites autres_actifs].freeze
  DEBTS = %w[dettes_financieres dettes_fournisseurs dettes_membres dettes_fiscales_sociales autres_dettes].freeze
  COMPUTED = %w[creances liquidites dettes_fournisseurs dettes_membres].freeze

  def patrimoine
    manual = fiscal_year.annex_assets
    computed = {
      "creances" => receivables_cents, "liquidites" => treasury_closing_cents,
      "dettes_fournisseurs" => debts.where.not(payment_type: "reimbursement").sum(:total_incl_vat_cents),
      "dettes_membres" => debts.where(payment_type: "reimbursement").sum(:total_incl_vat_cents)
    }
    {
      "avoirs" => AVOIRS.index_with { |key| computed.fetch(key) { manual[key].to_i } },
      "dettes" => DEBTS.index_with { |key| computed.fetch(key) { manual[key].to_i } }
    }
  end

  def legal_snapshot
    {
      "revenues" => legal_revenues, "expenses" => legal_expenses, "patrimoine" => patrimoine,
      "regles_evaluation" => fiscal_year.regles_evaluation,
      "droits_engagements" => fiscal_year.annex["droits_engagements"].to_s,
      "informations" => fiscal_year.annex["informations"].to_s
    }
  end

  # ── Contrôles avant clôture ───────────────────────────────────────────────
  def checks
    @checks ||= [
      (Check.new(:not_over, :blocking, 1, []) unless fiscal_year.over?),
      (Check.new(:previous_open, :blocking, 1, [ fiscal_year.previous ]) if fiscal_year.previous&.open?),
      relation_check(:planned_expenses, :blocking, expenses.where(status: "planned")),
      relation_check(:draft_revenues, :blocking, revenues.where(status: "draft")),
      relation_check(:unreconciled, :blocking, transactions.merge(Transaction.to_reconcile).order(:date, :id)),
      relation_check(:missing_documents_expenses, :warning, without_documents(registered_expenses)),
      relation_check(:missing_documents_revenues, :warning, without_documents(registered_revenues))
    ].compact
  end

  def blocking_checks = checks.select(&:blocking?)
  def warnings = checks.reject(&:blocking?)
  def closable? = blocking_checks.empty?

  # ── La forme figée ────────────────────────────────────────────────────────
  def to_snapshot
    {
      "structure" => { "id" => structure.id, "name" => structure.name,
                       "enterprise_number" => structure.enterprise_number, "vat_regime" => structure.vat_regime },
      "period" => { "starts_on" => starts_on.iso8601, "ends_on" => ends_on.iso8601 },
      "basis" => basis,
      "revenues_cents" => revenues_cents, "expenses_cents" => expenses_cents, "result_cents" => result_cents,
      "revenues_vat_cents" => revenues_vat_cents, "expenses_vat_cents" => expenses_vat_cents,
      "revenues_by_category" => revenues_by_category, "expenses_by_category" => expenses_by_category,
      "pieces" => records,
      "treasury" => accounts.map do |a|
        { "id" => a.id, "name" => a.name, "kind" => a.kind, "opening_cents" => a.opening_cents,
          "in_cents" => a.in_cents, "out_cents" => a.out_cents, "closing_cents" => a.closing_cents }
      end,
      "debts" => record_list(debts, "expense"),
      "receivables" => record_list(receivables, "revenue"),
      "warnings" => warnings.to_h { |c| [ c.key.to_s, c.count ] },
      "legal" => legal_snapshot,
      "computed_at" => Time.current.iso8601
    }
  end

  private

  def amount_column = basis == "ttc" ? :total_incl_vat_cents : :amount_excl_vat_cents

  def by_category(scope)
    scope.group(:category).sum(amount_column)
         .transform_keys { |k| k.to_s.strip }
         .each_with_object(Hash.new(0)) { |(k, v), h| h[k] += v }
         .sort_by { |_, v| -v.abs }
         .map { |category, cents| { "category" => category, "cents" => cents } }
  end

  def record_span(scope, kind)
    numbers = scope.where.not(piece_number: nil)
    first = numbers.order(:piece_year, :piece_number).first
    last = numbers.order(:piece_year, :piece_number).last
    { "count" => scope.count, "first" => first&.piece_reference, "last" => last&.piece_reference }
  end

  def record_list(scope, kind)
    rows = scope.order(Arel.sql(kind == "expense" ? EXPENSE_DATE : REVENUE_DATE), :id)
    {
      "count" => rows.count, "total_cents" => rows.sum(:total_incl_vat_cents),
      "items" => rows.limit(ITEMS_LIMIT).map do |record|
        { "id" => record.id, "reference" => record.piece_reference, "name" => record.name,
          "party" => kind == "expense" ? record.supplier : record.contact&.name,
          "date" => record.record_date&.iso8601, "total_cents" => record.total_incl_vat_cents }
      end
    }
  end

  def without_documents(scope)
    scope.where.missing(:documents_attachments)
  end

  def relation_check(key, level, scope)
    count = scope.count
    return if count.zero?
    Check.new(key, level, count, scope.limit(ITEMS_LIMIT).to_a)
  end
end
