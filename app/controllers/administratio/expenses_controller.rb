# Administratio — les DÉPENSES du hub (argent sortant). CRUD complet + filtre par
# statut + totaux. Hub-scopé via `current_hub.expenses`. Une dépense payée en espèces
# poste automatiquement un mouvement de caisse (géré dans le modèle).
class Administratio::ExpensesController < Administratio::BaseController
  include Administratio::EditionEnLigne
  include Administratio::DrawerEditing
  include Administratio::VersReact
  before_action :set_expense, only: %i[show edit update destroy remove_document champ]
  before_action :set_referentials, only: %i[new create edit update]

  # La liste est en React (`/app/administratif/depenses`, API `my/administratif/depenses`) :
  # mêmes filtres, mêmes noms de paramètres. La structure et la pièce ouverte sont
  # celles que le HUB connaît : une structure ou une pièce d'ailleurs ne s'emporte pas.
  def index
    redirige_vers_react(structure_id: current_hub.structures.find_by(id: params[:structure_id])&.id,
                        piece: current_hub.expenses.find_by(id: params[:piece])&.id)
  end

  # Fiche de la pièce + les mouvements bancaires qui la soldent (#404). Rendue en
  # modale dans la liste (turbo-frame `document_modal`) ou en page pleine par URL
  # directe — la vue choisit selon `turbo_frame_request?`.
  # Le panneau (Turbo Frame) reste servi ; la fiche en page est le tiroir React.
  def show
    return redirige_vers_react(id: @expense.id) unless turbo_frame_request?
    load_reconciliation
  end

  def new
    # 2026-10-22 — « Dupliquer » : le formulaire part d'une copie de la pièce.
    @source = current_hub.expenses.find(params[:dupliquer]) if params[:dupliquer].present?
    # Le formulaire est le tiroir React `?piece=nouvelle` : copie, mouvement de départ et Rapprochement de retour y voyagent.
    return if redirige_vers_react(dupliquer: @source&.id, depuis: mouvement_de_depart&.id, retour: retour_react_du_rapprochement)

    @expense = @source&.duplicata || current_hub.expenses.new(invoice_date: Date.current, status: "processing", vat_rate: current_hub.default_vat_rate)
    prefill_from_transaction
  end

  def create
    expense = current_hub.expenses.create!(expense_params)
    attach_documents(expense)
    if (tx = reconcile_transaction)
      tx.reconcile_with!(expense)
      return redirect_to safe_return_to || administratio_expenses_path, notice: t("flash.administratio_reconciliation.reconciled")
    end
    redirect_to administratio_expenses_path, notice: t("flash.administratio_expenses.created")
  rescue ActiveRecord::RecordInvalid => e
    @expense = e.record
    render :new, status: :unprocessable_entity
  end

  # Le formulaire de modification est le tiroir React (`mode=modifier`) ; le panneau (Turbo Frame) reste servi.
  def edit
    redirige_vers_react(id: @expense.id) unless turbo_frame_request?
  end

  def update
    @expense.update!(expense_params)
    attach_documents(@expense)
    # 2026-11-01 — modifiée dans le panneau : la rangée et la fiche se redessinent.
    if drawer_request?
      load_reconciliation
      return render_drawer_saved(@expense.reload, "administratio/expenses/show")
    end
    redirect_to administratio_expenses_path, notice: t("flash.administratio_expenses.updated")
  rescue ActiveRecord::RecordInvalid => e
    @expense = e.record
    render :edit, status: :unprocessable_entity
  end

  # #389 — retirer UNE pièce jointe sans toucher aux autres.
  # Audit comptable 2026-10-20 : le justificatif quitte la pièce mais le fichier
  # est conservé, et le retrait va au journal des pièces.
  def remove_document
    @expense.remove_document!(params[:attachment_id])
    redirect_to edit_administratio_expense_path(@expense), notice: t("flash.administratio_expenses.document_removed")
  end

  # Audit comptable 2026-10-20 — suppression encadrée : refusée si la pièce est
  # rapprochée, motif exigé si elle est numérotée ; tout part au journal.
  def destroy
    @expense.deletion_reason = params[:deletion_reason]
    @expense.destroy!
    redirect_to administratio_expenses_path, notice: t("flash.administratio_expenses.deleted")
  rescue ActiveRecord::RecordNotDestroyed => e
    redirect_to administratio_expense_path(@expense), alert: e.record.errors.full_messages.to_sentence
  end

  private

  def load_reconciliation
    @transactions = @expense.reconciled_transactions.includes(:cash_account).order(:date, :id)
    @reconciled_cents = @transactions.sum { |tx| tx.amount_cents.abs }
  end

  # #389 — les justificatifs s'AJOUTENT (attach), jamais par assignation
  # `documents=` qui REMPLACE les pièces existantes (perte de données constatée
  # le 2026-07-23 : un nouvel upload évincait l'ancienne pièce).
  def attach_documents(record)
    files = Array(params.dig(:expense, :documents)).reject(&:blank?)
    record.documents.attach(files) if files.any?
  end

  def set_expense
    @expense = current_hub.expenses.find(params[:id])
  end

  # ── Édition en ligne (Administratio::EditionEnLigne) ──────────────────────
  def piece_en_ligne = @expense
  def champs_en_ligne = %w[category status payment_date pole_ids supplier_contact_id invoice_date name amount_excl_vat total_incl_vat vat_rate project_id payment_type]

  # Le nom affiché du fournisseur (`supplier`) suit le contact choisi, comme sur
  # la page TVA : la liste lit d'abord ce nom.
  def appliquer_en_ligne(piece, field, brut)
    return super unless field == "supplier_contact_id"
    contact = (id = valeur_en_ligne(field, brut)) && current_hub.contacts.find(id)
    piece.update!(supplier_contact: contact, supplier: contact&.display_name.to_s)
  end

  def rangee_locals(expense)
    { ex: expense, reconciled_count: reconciled_counts_for([ expense ])[expense.id],
      reconciled_accounts: reconciled_accounts_for([ expense ])[expense.id],
      poles: current_hub.poles.where(enabled: true).order(:position) }
  end

  # ── Modale TVA : créer la dépense depuis un mouvement bancaire ──────────────
  # Pré-remplissage : libellés et dates du mouvement ; le TTC bancaire est saisi
  # TVA comprise au taux par défaut du hub (ajustable dans le formulaire) — la TVA
  # s'en déduit, le TTC reste celui du relevé au cent près.
  def prefill_from_transaction
    return unless (tx = reconcile_transaction)
    ttc = tx.amount_cents.abs
    @expense.assign_attributes(
      name: tx.memo.presence || tx.counterpart.presence || "",
      supplier: tx.counterpart.to_s, status: "paid", payment_type: "bank_transfer",
      invoice_date: tx.date, payment_date: tx.date, vat_rate: current_hub.default_vat_rate,
      vat_included: true, total_incl_vat_cents: ttc
    )
  end

  def reconcile_transaction
    id = params[:from_transaction].presence || params[:reconcile_transaction_id].presence
    return @reconcile_transaction if defined?(@reconcile_transaction) && @reconcile_transaction
    @reconcile_transaction = id && current_hub.transactions.find_by(id: id)
  end

  # Retour post-création (page TVA) — chemins internes uniquement.
  def safe_return_to
    CheminInterne.sur(params[:return_to])
  end

  def set_referentials
    @structures = current_hub.structures.ordered
    @poles = current_hub.poles.where(enabled: true).order(:position)
    @contacts = current_hub.contacts.order(:organisation_name, :last_name, :first_name)
    # #387 — libellés du référentiel de catégories (datalist ; la valeur reste libre).
    @category_labels = FinanceCategory.labels_for(current_hub, "expense")
    # Ventilation : tous les projets actifs du hub (plus limité aux activités Academy).
    @projects = current_hub.projects.active.where(is_template: false).includes(:pole).order(:name)
  end

  def expense_params
    params.require(:expense).permit(
      :name, :supplier, :supplier_contact_id, :pole_id, :structure_id, :amount_excl_vat_euros, :amount_euros, :vat_included, :vat_rate,
      :billing_zone, :expense_type, :category, :status, :payment_type, :paid_by,
      :invoice_date, :payment_date, :reimbursed, :notes, :eu_vat_rate, :supply_nature,
      pole_ids: [],
      lines_attributes: %i[id label amount_euros vat_rate _destroy],
      allocations_attributes: %i[id project_id amount_euros note _destroy]
    )
  end
end
