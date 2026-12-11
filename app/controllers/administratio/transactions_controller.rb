# Administratio — le GRAND LIVRE : tous les mouvements du hub, tous comptes confondus,
# filtrables par compte. CRUD manuel d'un mouvement (les mouvements d'espèces générés
# par les dépenses/recettes payées cash arriveront via le bookkeeper, incrément 2/3).
#
# 2026-11-01 (Michael) : la liste est un tableau « façon Airtable », comme les
# Recettes et Dépenses (#1791) : colonnes choisies par personne, édition en
# ligne (`champ`), totaux des entrées et sorties en pied, sans pagination ; un
# mouvement s'ouvre ET se modifie dans le panneau latéral (`show`).
class Administratio::TransactionsController < Administratio::BaseController
  include Administratio::EditionEnLigne
  include Administratio::VersReact

  # Les onglets de la liste : le rapprochement de chaque mouvement.
  ONGLETS = %w[to_reconcile reconciled ignored cash].freeze

  before_action :set_transaction, only: %i[show champ edit update destroy reconcile unreconcile ignore restore reconcile_panel reconcile_km reconcile_inscription]

  # Modale de rapprochement in-situ (page TVA) : chargée dans la turbo-frame
  # `reconcile_modal`, elle montre le même volet que l'écran Rapprochement — les
  # propositions notées (pièces, notes km, paiements en attente), créer la pièce,
  # écarter — sans quitter l'écran appelant.
  def reconcile_panel
    moteur = Transaction::Propositions.new(current_hub, [ @transaction ])
    @propositions = moteur.pour(@transaction)
    @evidente = moteur.evidente(@transaction)
    render layout: false
  end

  # Payer une note de frais km (génère sa dépense) et rapprocher le mouvement.
  def reconcile_km
    claim = current_hub.mileage_claims.with_status("approved").find(params[:claim_id])
    @transaction.reconcile_with_mileage_claim!(claim)
    redirect_back fallback_location: administratio_reconciliation_path, notice: t("flash.administratio_reconciliation.reconciled")
  rescue ActiveRecord::RecordInvalid => e
    redirect_back fallback_location: administratio_reconciliation_path, alert: e.record.errors.full_messages.to_sentence
  end

  # Encaisser un paiement en attente (inscription Academy / cotisation) : crée la
  # recette correspondante, marque le paiement payé (le payable est notifié par
  # l'invariant modèle) et rapproche le mouvement.
  def reconcile_inscription
    payment = Payment.where(status: "pending").find(params[:payment_id])
    return head :not_found unless payment.hub_id_for_reconciliation == current_hub.id

    @transaction.reconcile_with_payment!(payment)
    redirect_back fallback_location: administratio_reconciliation_path, notice: t("flash.administratio_reconciliation.reconciled")
  rescue ActiveRecord::RecordInvalid => e
    redirect_back fallback_location: administratio_reconciliation_path, alert: e.record.errors.full_messages.to_sentence
  end

  # La liste, la fiche, « nouveau » et « modifier » sont l'écran React `/app/administratif/mouvements` (la fiche
  # EST son formulaire). Compte et mouvement ouvert sont ceux du hub. Le panneau (Turbo Frame) reste servi.
  def index
    return if redirige_vers_react(cash_account_id: id_du_hub(current_hub.cash_accounts, params[:cash_account_id]),
                                  status: chaine(params[:status]).presence_in(ONGLETS), q: chaine(params[:q]).to_s.strip.first(200).presence,
                                  piece: id_du_hub(current_hub.transactions, params[:piece]),
                                  exercice: exercice_annee || Administratio::Exercice::TOUS)

    @accounts = current_hub.cash_accounts.ordered
    @caisse = CashAccount.caisse_for(current_hub)
    base = par_exercice(current_hub.transactions) # 2026-10-22 — l'exercice de la barre
    @current_account = current_hub.cash_accounts.find_by(id: params[:cash_account_id]) if params[:cash_account_id].present?
    base = base.where(cash_account_id: @current_account.id) if @current_account
    # #403 — recherche plein-texte contrepartie + mémo (même ILIKE que le
    # Rapprochement et que l'API).
    @query = params[:q].to_s.strip.presence
    if @query
      base = base.where("counterpart ILIKE :q OR memo ILIKE :q OR category ILIKE :q",
                        q: "%#{Transaction.sanitize_sql_like(@query)}%")
    end
    @counts_by_status = ONGLETS.index_with { |onglet| filtre_onglet(base, onglet).count }
    @count_all = base.count
    @status = params[:status].presence_in(ONGLETS)
    scope = @status ? filtre_onglet(base, @status) : base

    @total_count = scope.count
    @credit_cents = scope.credits.sum(:amount_cents)
    @debit_cents = scope.debits.sum(:amount_cents)
    @transactions = scope.includes(:cash_account, :reconciled_document, :coda_import).recent
    @category_labels = current_hub.transactions.where.not(category: [ nil, "" ]).distinct.order(:category).limit(200).pluck(:category)
    @transaction = @caisse.transactions.new(date: Date.current, direction: "out", amount_cents: nil) # #252 — montant vide (le défaut DB 0 préremplissait « 0.0 »)
    @piece = current_hub.transactions.find_by(id: params[:piece]) if params[:piece].present?
  end

  # 2026-11-01 — le mouvement dans le panneau latéral : sa fiche EST son
  # formulaire (on corrige sans quitter le tableau). Par URL directe, la page
  # d'édition complète.
  def show
    return redirige_vers_react(id: @transaction.id) unless turbo_frame_request?

    @accounts = current_hub.cash_accounts.ordered
    render :show
  end

  def new
    return if redirige_vers_react

    @accounts = current_hub.cash_accounts.ordered
    @transaction = CashAccount.caisse_for(current_hub).transactions.new(date: Date.current, direction: "out", amount_cents: nil) # #252 — montant vide (le défaut DB 0 préremplissait « 0.0 »)
  end

  def create
    account = pick_account
    account.transactions.create!(transaction_params)
    redirect_back fallback_location: administratio_transactions_path, notice: t("flash.administratio_transactions.created")
  rescue ActiveRecord::RecordInvalid => e
    redirect_back fallback_location: administratio_transactions_path, alert: e.record.errors.full_messages.to_sentence
  end

  def edit
    return if redirige_vers_react(id: @transaction.id)

    @accounts = current_hub.cash_accounts.ordered
  end

  def update
    attributs = transaction_params
    if params[:tiroir].present?
      # Le panneau : un mouvement figé (banque, caisse) garde date, sens et montant ;
      # les autres peuvent changer de compte (résolu dans le hub).
      if helpers.mouvement_fige(@transaction)
        attributs = attributs.except(:amount_euros, :direction, :date)
      elsif (compte = params.dig(:transaction, :cash_account_id)).present?
        @transaction.cash_account = current_hub.cash_accounts.find(compte)
      end
    end
    @transaction.update!(attributs)
    return rendre_tiroir(enregistre: true) if params[:tiroir].present?
    redirect_to administratio_transactions_path, notice: t("flash.administratio_transactions.updated")
  rescue ActiveRecord::RecordInvalid => e
    return rendre_tiroir(status: :unprocessable_entity) if params[:tiroir].present?
    redirect_to edit_administratio_transaction_path(@transaction), alert: e.record.errors.full_messages.to_sentence
  end

  # Audit comptable 2026-10-20 — suppression encadrée : refusée si le mouvement
  # est rapproché ou né d'une pièce payée en espèces, motif exigé ; tout part au
  # journal des pièces.
  def destroy
    @transaction.deletion_reason = params[:deletion_reason]
    @transaction.destroy!
    redirect_to administratio_transactions_path, notice: t("flash.administratio_transactions.deleted")
  rescue ActiveRecord::RecordNotDestroyed => e
    redirect_to edit_administratio_transaction_path(@transaction, anchor: "suppression"), alert: e.record.errors.full_messages.to_sentence
  end

  # inc. 5 — rapprocher ce mouvement avec une dépense/recette (résolue dans le hub).
  def reconcile
    doc = reconcilable_document
    return redirect_back(fallback_location: administratio_reconciliation_path, alert: t("flash.administratio_reconciliation.not_found")) unless doc
    already = Transaction.find_by(reconciled_document: doc)
    if already && already.id != @transaction.id
      return redirect_back(fallback_location: administratio_reconciliation_path, alert: t("flash.administratio_reconciliation.already"))
    end
    @transaction.reconcile_with!(doc)
    redirect_back fallback_location: administratio_reconciliation_path, notice: t("flash.administratio_reconciliation.reconciled")
  rescue ActiveRecord::RecordInvalid => e
    redirect_back fallback_location: administratio_reconciliation_path, alert: e.record.errors.full_messages.to_sentence
  end

  def unreconcile
    @transaction.unreconcile!
    redirect_back fallback_location: administratio_reconciliation_path, notice: t("flash.administratio_reconciliation.unreconciled")
  rescue ActiveRecord::RecordInvalid => e
    redirect_back fallback_location: administratio_reconciliation_path, alert: e.record.errors.full_messages.to_sentence
  end

  # Écarter un mouvement sans pièce (frais bancaires, virement interne…) de la file.
  def ignore
    @transaction.update!(status: "ignored")
    redirect_back fallback_location: administratio_reconciliation_path, notice: t("flash.administratio_reconciliation.ignored")
  end

  def restore
    @transaction.update!(status: "unmatched")
    redirect_back fallback_location: administratio_reconciliation_path, notice: t("flash.administratio_reconciliation.restored")
  end

  private

  def filtre_onglet(scope, onglet)
    case onglet
    when "to_reconcile" then scope.to_reconcile
    when "reconciled" then scope.where.not(reconciled_document_id: nil)
    when "ignored" then scope.where(status: "ignored")
    when "cash" then scope.where.not(source: "manual")
    end
  end

  # Le panneau après « Enregistrer » : la rangée du tableau suit, et le panneau
  # se redessine (enregistré, ou les erreurs à leur place).
  def rendre_tiroir(status: :ok, enregistre: false)
    @accounts = current_hub.cash_accounts.ordered
    flux = [ turbo_stream.replace("document_modal", template: "administratio/transactions/show", locals: { enregistre: enregistre }) ]
    if enregistre
      flux << turbo_stream.replace(helpers.dom_id(@transaction, :rangee), partial: "rangee", locals: rangee_locals(@transaction.reload).merge(courante: true))
      flux << turbo_stream.update("liste-annonce", t("administratio.liste.en_ligne.enregistre"))
    end
    render turbo_stream: flux, status: status
  end

  # ── Édition en ligne (Administratio::EditionEnLigne) ──────────────────────
  # Un mouvement venu de la banque (CODA) ou né d'une pièce payée en espèces
  # garde sa date, son compte et son montant : ce sont ceux de l'extrait ou de
  # la pièce. Sa contrepartie, sa note et sa catégorie se corrigent.
  CHAMPS_FIGES = %w[date cash_account_id credit debit].freeze

  def piece_en_ligne = @transaction
  def champs_en_ligne = %w[date cash_account_id counterpart memo category credit debit]
  def rangee_locals(transaction) = { tx: transaction, accounts: current_hub.cash_accounts.ordered }

  def appliquer_en_ligne(transaction, field, brut)
    if CHAMPS_FIGES.include?(field) && helpers.mouvement_fige(transaction)
      transaction.errors.add(field.to_sym, helpers.mouvement_fige(transaction))
      raise ActiveRecord::RecordInvalid, transaction
    end
    case field
    when "credit", "debit" then appliquer_montant_mouvement(transaction, field, brut)
    when "cash_account_id" then transaction.update!(cash_account: current_hub.cash_accounts.find(brut))
    when "memo" then transaction.update!(memo: brut.to_s.strip.presence)
    when "counterpart", "category" then transaction.update!(field => brut.to_s.strip) # NOT NULL, vide = ""
    else super
    end
  end

  # L'entrée ou la sortie : le montant saisi (positif) et la colonne disent le
  # sens. Saisir dans la colonne vide retourne le sens du mouvement.
  def appliquer_montant_mouvement(transaction, field, brut)
    texte = brut.to_s.gsub(/[[:space:]€]/, "").delete_prefix("-").delete_prefix("−")
    unless texte.match?(/\A\d+([.,]\d{1,2})?\z/)
      transaction.errors.add(field.to_sym, t("administratio.liste.en_ligne.montant_invalide"))
      raise ActiveRecord::RecordInvalid, transaction
    end
    transaction.update!(direction: (field == "credit" ? "in" : "out"), amount_euros: texte)
  end

  # Résout la pièce à rapprocher via current_hub → aucune fuite inter-hubs.
  def reconcilable_document
    case params[:document_type]
    when "Expense" then current_hub.expenses.find_by(id: params[:document_id])
    when "Revenue" then current_hub.revenues.find_by(id: params[:document_id])
    when "VatDeclaration" then current_hub.vat_declarations.find_by(id: params[:document_id])
    end
  end

  # Toujours résoudre le compte via current_hub → aucune fuite inter-hubs.
  def pick_account
    id = params.dig(:transaction, :cash_account_id)
    (id.present? && current_hub.cash_accounts.find_by(id: id)) || CashAccount.caisse_for(current_hub)
  end

  def set_transaction
    @transaction = current_hub.transactions.find(params[:id])
  end

  def transaction_params
    params.require(:transaction).permit(:amount_euros, :direction, :date, :counterpart, :memo, :category)
  end
end
