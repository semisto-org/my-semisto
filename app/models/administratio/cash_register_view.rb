# v2 (A7) : la Caisse d'Administratif, composée pour l'écran React
# (`/app/administration/cash`), jumelle de l'écran v1
# (`Administratio::CaisseController#show`, `administratio/caisse/show`).
#
# Une caisse PAR structure (#405), créée à la demande comme en v1. La carte de
# solde porte sur TOUS les mouvements (le solde reste le solde), les
# mouvements et leurs totaux sur l'exercice de la barre. Tout est en cents,
# sommé en base : aucun calcul en virgule flottante.
#
# Le verrou d'exercice : chaque ligne dit si elle est dans un exercice clôturé
# (`fiscal_locked`) et ce qui s'y modifie encore ; `closings` donne les plages
# fermées de la structure, pour que l'écran prévienne avant d'envoyer une
# saisie que le modèle refuserait (`FiscalYearGuarded`).
class Administratio::CashRegisterView
  TABLE = "caisse".freeze
  CAP = 5_000

  attr_reader :hub, :user, :structure, :period

  def initialize(hub:, user:, structure:, period:, cap: CAP)
    @hub = hub
    @user = user
    @structure = structure
    @period = period
    @cap = cap
  end

  def cash_register = @cash_register ||= CashAccount.cash_register_for(hub, structure: structure)

  def as_json(*)
    all = cash_register.transactions
    transactions = period ? all.where(date: period) : all
    total = transactions.count
    balance = all.sum(:amount_cents)
    closings = Administratio::TransactionRow.closings(hub)
    {
      cash_register: { id: cash_register.id, name: cash_register.name, structure_id: cash_register.structure_id },
      balance: { cents: balance, entries: all.credits.sum(:amount_cents), exits: all.debits.sum(:amount_cents).abs, negatif: balance.negative? },
      period: period && { from: period.first.iso8601, until: period.last.iso8601 },
      totals: { number: total, entries: transactions.credits.sum(:amount_cents),
                exits: transactions.debits.sum(:amount_cents).abs, net: transactions.sum(:amount_cents) },
      columns: Administratio::ExpensesView.columns_json(Administratio::TableColumns.for(user, TABLE), TABLE),
      rows: transactions.recent.includes(:cash_account, :reconciled_document).limit(@cap)
                        .map { |tx| Administratio::TransactionRow.as_json(tx, closings) },
      cap: @cap,
      truncated: total > @cap,
      closings: hub.fiscal_years.closed.where(structure_id: cash_register.structure_id).order(:starts_on)
                   .map { |fy| { from: fy.starts_on.iso8601, until: fy.ends_on.iso8601, label: fy.label } },
      categories: hub.transactions.where.not(category: [ nil, "" ]).distinct.order(:category).limit(200).pluck(:category),
      ledger_url: Administratio::ReactLinks.to("transactions", cash_account_id: cash_register.id)
    }
  end
end
