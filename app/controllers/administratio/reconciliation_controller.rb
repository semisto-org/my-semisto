# Administratio — le RAPPROCHEMENT : chaque mouvement bancaire saisi trouve sa pièce.
#
# Rapprochement « parfait » (Michael, 2026-10-20) — un écran en deux volets, comme la
# maquette « 4 · Rapprochement » d'Administratif façon Stripe : la FILE des mouvements
# à gauche (les évidents en tête, chacun avec son indice : sûr, N pistes, aucune), le
# MOUVEMENT CHOISI à droite avec ses propositions notées par `Transaction::Propositions`
# (date et écart, contrepartie, référence, statut, raisons) et les autres gestes :
# créer la pièce, en chercher une autre, écarter. Clavier : J/K, Entrée, E, N.
#
# Trois onglets : à traiter, écartés (remettre), rapprochés (défaire). Les filtres
# (recherche, compte, sens, mois) restent ceux d'avant.
class Administratio::ReconciliationController < Administratio::BaseController
  include Administratio::VersReact

  PER_PAGE = 50
  VUES = %w[a_traiter ecartes rapproches].freeze

  # La page est l'écran React `/app/administration/reconciliation` (mêmes filtres, mêmes onglets, J/K/Entrée/E/N) :
  # compte, mouvement et mois sont ceux du hub. Le volet d'un mouvement (Turbo Frame) reste servi.
  def show
    return if !turbo_frame_request? && redirige_vers_react(**rapprochement_borne(params), fiscal_year: exercice_annee || Administratio::Exercice::TOUS)

    @accounts = current_hub.cash_accounts.ordered
    @vue = params[:vue].presence_in(VUES) || "a_traiter"
    # 2026-10-22 — la file, les onglets et leurs compteurs suivent l'exercice de la barre.
    transactions = par_exercice(current_hub.transactions)
    base = transactions.to_reconcile

    @count_open    = base.count
    @count_done    = transactions.where.not(reconciled_document_id: nil).count
    @count_ignored = transactions.ignored_manual.count
    @total_open_cents = base.sum("ABS(amount_cents)")

    @months = base.distinct.pluck(Arel.sql("date_trunc('month', date)::date")).compact.sort.reverse
    @account = @accounts.detect { |a| a.id.to_s == params[:account] }
    @direction = params[:direction].presence_in(%w[in out])
    @month = @months.detect { |m| m.strftime("%Y-%m") == params[:month] }
    @query = params[:q].to_s.strip.presence
    @filtered = @query.present? || @account || @direction || @month

    case @vue
    when "a_traiter" then file_a_traiter(filtrer(base))
    when "ecartes"
      @rows = paginate(filtrer(transactions.ignored_manual).recent).includes(:cash_account)
    when "rapproches"
      @rows = paginate(filtrer(transactions.where.not(reconciled_document_id: nil)).recent)
                .includes(:cash_account, :reconciled_document)
    end
  end

  private

  def filtrer(scope)
    scope = scope.where(cash_account_id: @account.id) if @account
    scope = (@direction == "in" ? scope.credits : scope.debits) if @direction
    scope = scope.where(date: @month..@month.end_of_month) if @month
    if @query
      scope = scope.where("counterpart ILIKE :q OR memo ILIKE :q", q: "%#{ActiveRecord::Base.sanitize_sql_like(@query)}%")
    end
    scope
  end

  # La file : tous les mouvements filtrés, notés en une passe (quatre requêtes pour
  # toutes les candidates), les évidents d'abord, puis par date. Paginée en mémoire.
  def file_a_traiter(scope)
    all = scope.recent.includes(:cash_account).to_a
    @moteur = Transaction::Propositions.new(current_hub, all)
    ready, remainder = all.partition { @moteur.evidente(_1) }
    @ready_count = ready.size
    file = ready + remainder
    @filtered_count = file.size
    @pages = [ (file.size.to_f / PER_PAGE).ceil, 1 ].max
    @page = params[:page].to_i.clamp(1, @pages)
    @file = file.slice((@page - 1) * PER_PAGE, PER_PAGE) || []

    # Le mouvement choisi : celui de l'adresse ; s'il vient d'être traité, celui
    # qui le suivait dans la file (`suivant`) ; sinon le premier.
    ids = @file.map(&:id)
    chosen = [ params[:tx], params[:suivant] ].map(&:to_i).find { ids.include?(_1) }
    @selected = chosen ? @file.find { _1.id == chosen } : @file.first
    return unless @selected

    index = @file.index(@selected)
    @suivant = @file[index + 1]
    @precedent = index.positive? ? @file[index - 1] : nil
    @propositions = @moteur.pour(@selected)
    @evidente = @moteur.evidente(@selected)
    @recherche = params[:chercher].to_s.strip.presence
    @resultats = Transaction::RecherchePieces.new(current_hub, @selected, @recherche).resultats if @recherche
  end
end
