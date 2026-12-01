# ISC-1514 — LA SEULE PORTE vers les pièces de la lentille Finances.
#
# Un `Scope`, c'est un hub et, au choix, UNE structure (Semisto ASBL,
# Yggdrasil…) ou toutes (`structure: nil`). Chaque query de `Financio::` part
# d'ici ; aucune ne touche `Expense` ou `Revenue` directement. C'est ce qui
# tient deux promesses à la fois : l'isolation entre hubs (tout part de
# `hub.expenses`, jamais d'un `Expense.all`), et le filtre par structure — que
# `Reports::FinanceQuery` n'avait pas, et qui compte ici plus qu'ailleurs :
# deux ASBL, ce sont deux caisses qui ne se mélangent pas.
#
# TROIS CONVENTIONS, écrites une fois pour tous les écrans :
#
#   • RÉALISÉ ≠ PRÉVU. Une dépense au statut `planned` n'a pas encore eu lieu :
#     elle nourrit la projection, jamais le résultat. Une recette `draft` (un
#     devis accepté que personne n'a encore facturé) non plus.
#   • La DATE d'une pièce est sa date de facture, à défaut sa création — la
#     règle des scopes `for_period` d'Administratif, reprise telle quelle.
#   • HT partout, sauf là où l'argent bouge vraiment (trésorerie, encours) :
#     on paie et on encaisse TTC, et une projection de trésorerie en HT
#     mentirait d'autant.
module Financio
  class Scope
    EXPENSE_DATE = "COALESCE(expenses.invoice_date, expenses.created_at::date)".freeze
    REVENUE_DATE = "COALESCE(revenues.date, revenues.created_at::date)".freeze

    REALIZED_REVENUE_STATUSES = %w[confirmed received].freeze

    attr_reader :hub, :structure, :today

    def initialize(hub:, structure: nil, today: Date.current)
      @hub = hub
      @structure = structure
      @today = today
    end

    def all_structures? = structure.nil?

    def all_expenses = structure ? hub.expenses.where(structure: structure) : hub.expenses
    def all_revenues = structure ? hub.revenues.where(structure: structure) : hub.revenues

    def expenses = all_expenses.where.not(status: "planned")
    def planned_expenses = all_expenses.where(status: "planned")
    def revenues = all_revenues.where(status: REALIZED_REVENUE_STATUSES)

    def expenses_in(range) = expenses.where("#{EXPENSE_DATE} BETWEEN ? AND ?", range.first, range.last)
    def revenues_in(range) = revenues.where("#{REVENUE_DATE} BETWEEN ? AND ?", range.first, range.last)

    def cash_accounts = structure ? hub.cash_accounts.where(structure: structure) : hub.cash_accounts
    def transactions = Transaction.where(cash_account_id: cash_accounts.select(:id))

    # Les mouvements qui sont de l'argent qui entre ou qui sort VRAIMENT. Un
    # mouvement « écarté » est un virement interne (vers l'épargne, un versement
    # Stripe vers Triodos) : le compter dans les charges doublerait la sortie.
    def real_transactions = transactions.where.not(status: "ignored")

    # ISC-1511 — rien du tout : ni pièce, ni compte. L'écran le dit au lieu
    # d'afficher des zéros qui se liraient comme « tout va bien ».
    def empty?
      !all_expenses.exists? && !all_revenues.exists? && !transactions.exists?
    end

    # Les heures déclarées dans les projets du hub. Un pointage vit dans un
    # recording : jeté à la corbeille ou archivé, il ne compte plus — la règle
    # de Conceptio (`design_recordings.active`), reprise telle quelle. Les
    # heures n'ont pas de structure : elles appartiennent au hub.
    def self.timesheets_for(hub, project_ids: nil)
      buckets = project_ids || hub.projects.select(:id)
      Timesheet.joins(:recording)
               .where(recordings: { status: "active", recordable_type: "Timesheet", bucket_id: buckets })
    end

    def timesheets(project_ids: nil) = self.class.timesheets_for(hub, project_ids: project_ids)

    def year_to_date = today.beginning_of_year..today
    def same_period_last_year = (today.beginning_of_year - 1.year)..(today - 1.year)
  end
end
