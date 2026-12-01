# Administratio — l'ACCUEIL d'Administratif (façon Stripe, PR 2) : les indicateurs de
# la période (recettes, dépenses, résultat, caisse) avec leur écart à la même période
# de l'an passé et leur courbe mensuelle, puis ce qui demande un geste (« À
# traiter », `AdministratioAccueil`), les échéances et les pièces récentes. Lecture
# pure — agrège dépenses/recettes/transactions.
class Administratio::OverviewController < Administratio::BaseController
  EXPENSE_DATE = "COALESCE(invoice_date, DATE(created_at))".freeze
  REVENUE_DATE = "COALESCE(date, DATE(created_at))".freeze

  def show
    # #405 — sans structure choisie, tout le hub ; avec une structure, chaque
    # agrégat s'y restreint (indicateurs, « À traiter », échéances).
    set_structure_filter
    set_period
    expenses = scoped_to_structure(current_hub.expenses)
    revenues = scoped_to_structure(current_hub.revenues)
    @caisse = CashAccount.caisse_for(current_hub, structure: @filter_structure)

    period_revenues = revenues.where("#{REVENUE_DATE} BETWEEN ? AND ?", @range.first, @range.last)
    @revenues_ttc_cents = period_revenues.sum(:total_incl_vat_cents)
    @expenses_ttc_cents = expenses.where("#{EXPENSE_DATE} BETWEEN ? AND ?", @range.first, @range.last).sum(:total_incl_vat_cents)
    @net_cents = @revenues_ttc_cents - @expenses_ttc_cents
    # #388 — part de la période reversée au fonctionnement de l'ASBL (indicateur).
    @contributions_cents = period_revenues.contributions_cents

    # Écart à la même période de l'an passé, « à date » : du début de la période
    # à aujourd'hui, comparé au même intervalle un an plus tôt (nil sans base).
    a_date = [ @range.last, Date.current ].min
    previous = (@range.first.prev_year)..(a_date.prev_year)
    prev_revenues = revenues.where("#{REVENUE_DATE} BETWEEN ? AND ?", previous.first, previous.last).sum(:total_incl_vat_cents)
    prev_expenses = expenses.where("#{EXPENSE_DATE} BETWEEN ? AND ?", previous.first, previous.last).sum(:total_incl_vat_cents)
    cur_revenues = revenues.where("#{REVENUE_DATE} BETWEEN ? AND ?", @range.first, a_date).sum(:total_incl_vat_cents)
    cur_expenses = expenses.where("#{EXPENSE_DATE} BETWEEN ? AND ?", @range.first, a_date).sum(:total_incl_vat_cents)
    @revenues_delta = delta(cur_revenues, prev_revenues)
    @expenses_delta = delta(cur_expenses, prev_expenses)

    @accueil = AdministratioAccueil.new(hub: current_hub, user: Current.user, structure: @filter_structure, periode: exercice_periode)
    @revenues_series = @accueil.serie_mensuelle(revenues, REVENUE_DATE, @range)
    @expenses_series = @accueil.serie_mensuelle(expenses, EXPENSE_DATE, @range)
    @net_series = @revenues_series.zip(@expenses_series).map { |r, e| r - e }
    @caisse_series = @accueil.solde_mensuel(@caisse, @range)
    # 2026-10-22 — un exercice passé montre la caisse à sa date de fin.
    @caisse_au = @range.last if @range.last < Date.current
    @caisse_solde_cents = @caisse_au ? @caisse.transactions.where(date: ..@caisse_au).sum(:amount_cents) : @caisse.balance_cents

    # 2026-11-01 — paiements à faire et recettes en attente, sans borne d'exercice.
    @outstanding = OutstandingPayments.new(hub: current_hub, structure: @filter_structure)

    @recent_expenses = expenses.for_period(exercice_periode).recent.includes(:pole).limit(5)
    @recent_revenues = revenues.for_period(exercice_periode).recent.includes(:pole).limit(5)
    @has_any = expenses.exists? || revenues.exists? || @caisse.transactions.exists?
  end

  private

  # La période : l'exercice choisi dans la barre (2026-10-22 ; l'exercice en
  # cours avec « tous les exercices »), ou le trimestre en cours (`period=2026-T4`)
  # au choix du contrôle segmenté de l'en-tête — proposé seulement quand il
  # tombe dans l'exercice. Le nom n'est pas `quarter`, pour ne pas se confondre
  # avec le filtre des listes.
  def set_period
    @range = exercice_periode || Date.current.all_year
    @year = exercice_annee || Date.current.year
    @current_quarter = VatReturn::Quarter.of(Date.current)
    @current_quarter = nil unless @range.cover?(Date.current)
    @quarter = @current_quarter if @current_quarter && VatReturn::Quarter.from_key(params[:period]) == @current_quarter
    @range = @quarter.range if @quarter
  end

  # Écart relatif en pour cent, arrondi ; nil sans base de comparaison.
  def delta(now, before)
    return nil unless before.positive?
    ((now - before) * 100.0 / before).round
  end

  # Restreint un scope à la structure sélectionnée, ou le laisse entier (« toutes »).
  def scoped_to_structure(scope)
    @filter_structure ? scope.where(structure_id: @filter_structure.id) : scope
  end
end
