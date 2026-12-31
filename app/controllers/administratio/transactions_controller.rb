# Administratio — le GRAND LIVRE : tous les mouvements du hub, tous comptes confondus,
# filtrables par compte. CRUD manuel d'un mouvement (les mouvements d'espèces générés
# par les dépenses/recettes payées cash arriveront via le bookkeeper, incrément 2/3).
#
# 2026-11-01 (Michael) : la liste est un tableau « façon Airtable », comme les
# Recettes et Dépenses (#1791) : colonnes choisies par personne, édition en
# ligne (`champ`), totaux des entrées et sorties en pied, sans pagination ; un
# mouvement s'ouvre ET se modifie dans le panneau latéral (`show`).
class Administratio::TransactionsController < Administratio::BaseController
  include Administratio::InlineEditing
  include Administratio::ToReact

  # Les onglets de la liste : le rapprochement de chaque mouvement.
  TABS = %w[to_reconcile reconciled ignored cash].freeze

  before_action :set_transaction, only: %i[show champ edit update destroy reconcile unreconcile ignore restore reconcile_panel reconcile_km reconcile_inscription]

  # Modale de rapprochement in-situ (page TVA) : chargée dans la turbo-frame
  # `reconcile_modal`, elle montre le même volet que l'écran Rapprochement — les
  # propositions notées (pièces, notes km, paiements en attente), créer la pièce,
  # écarter — sans quitter l'écran appelant.
  def reconcile_panel
    engine = Transaction::ProposalsList.new(current_hub, [ @transaction ])
    @proposals = engine.pour(@transaction)
    @obvious = engine.evidente(@transaction)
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
  #
  # 2026-12-04 — ou une inscription avec un solde dû (`participant_id`) : le
  # paiement du montant reçu est posé puis encaissé.
  def reconcile_inscription
    if params[:participant_id].present?
      participant = Participant.find(params[:participant_id])
      return head :not_found unless participant.bucket&.hub_id == current_hub.id

      @transaction.reconcile_with_registration!(participant)
    else
      payment = Payment.where(status: "pending").find(params[:payment_id])
      return head :not_found unless payment.hub_id_for_reconciliation == current_hub.id

      @transaction.reconcile_with_payment!(payment)
    end
    redirect_back fallback_location: administratio_reconciliation_path, notice: t("flash.administratio_reconciliation.reconciled")
  rescue ActiveRecord::RecordInvalid => e
    redirect_back fallback_location: administratio_reconciliation_path, alert: e.record.errors.full_messages.to_sentence
  end

  # La liste, la fiche, « nouveau » et « modifier » sont l'écran React `/app/administration/transactions` (la fiche
  # EST son formulaire). Compte et mouvement ouvert sont ceux du hub. Le panneau (Turbo Frame) reste servi.
  def index
    redirects_to_react(cash_account_id: resolved_hub_id(current_hub.cash_accounts, params[:cash_account_id]),
                        status: chaine(params[:status]).presence_in(TABS), q: chaine(params[:q]).to_s.strip.first(200).presence,
                        record: resolved_hub_id(current_hub.transactions, params[:piece]),
                        fiscal_year: fiscal_year_year || Administratio::FiscalYearScope::ALL)
  end

  # 2026-11-01 — le mouvement dans le panneau latéral : sa fiche EST son
  # formulaire (on corrige sans quitter le tableau). Par URL directe, la page
  # d'édition complète.
  def show
    return redirects_to_react(id: @transaction.id) unless turbo_frame_request?

    @accounts = current_hub.cash_accounts.ordered
    render :show
  end

  def new
    redirects_to_react
  end

  def create
    account = pick_account
    account.transactions.create!(transaction_params)
    redirect_back fallback_location: administratio_transactions_path, notice: t("flash.administratio_transactions.created")
  rescue ActiveRecord::RecordInvalid => e
    redirect_back fallback_location: administratio_transactions_path, alert: e.record.errors.full_messages.to_sentence
  end

  def edit
    redirects_to_react(id: @transaction.id)
  end

  def update
    attributes = transaction_params
    if params[:tiroir].present?
      # Le panneau : un mouvement figé (banque, caisse) garde date, sens et montant ;
      # les autres peuvent changer de compte (résolu dans le hub).
      if helpers.frozen_transaction(@transaction)
        attributes = attributes.except(:amount_euros, :direction, :date)
      elsif (account = params.dig(:transaction, :cash_account_id)).present?
        @transaction.cash_account = current_hub.cash_accounts.find(account)
      end
    end
    @transaction.update!(attributes)
    return render_drawer(enregistre: true) if params[:tiroir].present?
    redirect_to administratio_transactions_path, notice: t("flash.administratio_transactions.updated")
  rescue ActiveRecord::RecordInvalid => e
    return render_drawer(status: :unprocessable_entity) if params[:tiroir].present?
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

  # Le panneau après « Enregistrer » : la rangée du tableau suit, et le panneau
  # se redessine (enregistré, ou les erreurs à leur place).
  def render_drawer(status: :ok, enregistre: false)
    @accounts = current_hub.cash_accounts.ordered
    stream = [ turbo_stream.replace("document_modal", template: "administratio/transactions/show", locals: { enregistre: enregistre }) ]
    if enregistre
      stream << turbo_stream.replace(helpers.dom_id(@transaction, :rangee), partial: "rangee", locals: row_locals(@transaction.reload).merge(courante: true))
      stream << turbo_stream.update("liste-annonce", t("administratio.liste.en_ligne.enregistre"))
    end
    render turbo_stream: stream, status: status
  end

  # ── Édition en ligne (Administratio::InlineEditing) ──────────────────────
  # Un mouvement venu de la banque (CODA) ou né d'une pièce payée en espèces
  # garde sa date, son compte et son montant : ce sont ceux de l'extrait ou de
  # la pièce. Sa contrepartie, sa note et sa catégorie se corrigent.
  FROZEN_FIELDS = %w[date cash_account_id credit debit].freeze

  def inline_record = @transaction
  def inline_fields = %w[date cash_account_id counterpart memo category credit debit]
  def row_locals(transaction) = { tx: transaction, accounts: current_hub.cash_accounts.ordered }

  def apply_online(transaction, field, raw)
    if FROZEN_FIELDS.include?(field) && helpers.frozen_transaction(transaction)
      transaction.errors.add(field.to_sym, helpers.frozen_transaction(transaction))
      raise ActiveRecord::RecordInvalid, transaction
    end
    case field
    when "credit", "debit" then apply_transaction_amount(transaction, field, raw)
    when "cash_account_id" then transaction.update!(cash_account: current_hub.cash_accounts.find(raw))
    when "memo" then transaction.update!(memo: raw.to_s.strip.presence)
    when "counterpart", "category" then transaction.update!(field => raw.to_s.strip) # NOT NULL, vide = ""
    else super
    end
  end

  # L'entrée ou la sortie : le montant saisi (positif) et la colonne disent le
  # sens. Saisir dans la colonne vide retourne le sens du mouvement.
  def apply_transaction_amount(transaction, field, raw)
    text = raw.to_s.gsub(/[[:space:]€]/, "").delete_prefix("-").delete_prefix("−")
    unless text.match?(/\A\d+([.,]\d{1,2})?\z/)
      transaction.errors.add(field.to_sym, t("administratio.liste.en_ligne.montant_invalide"))
      raise ActiveRecord::RecordInvalid, transaction
    end
    transaction.update!(direction: (field == "credit" ? "in" : "out"), amount_euros: text)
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
    (id.present? && current_hub.cash_accounts.find_by(id: id)) || CashAccount.cash_register_for(current_hub)
  end

  def set_transaction
    @transaction = current_hub.transactions.find(params[:id])
  end

  def transaction_params
    params.require(:transaction).permit(:amount_euros, :direction, :date, :counterpart, :memo, :category)
  end
end
