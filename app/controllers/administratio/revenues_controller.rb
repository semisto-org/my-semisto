# Administratio — les RECETTES du hub (argent entrant). Miroir de ExpensesController :
# CRUD + filtre par statut + totaux. Hub-scopé. Encaissée en espèces → crédite la caisse.
class Administratio::RevenuesController < Administratio::BaseController
  include Administratio::EditionEnLigne
  include Administratio::DrawerEditing
  include Administratio::VersReact
  before_action :set_revenue, only: %i[show edit update destroy remove_document champ]
  before_action :set_referentials, only: %i[new create edit update]

  # La liste est en React (`/app/administratif/recettes`, API `my/administratif/recettes`) :
  # mêmes filtres, mêmes noms de paramètres (voir `ExpensesController#index`).
  def index
    redirige_vers_react(structure_id: current_hub.structures.find_by(id: params[:structure_id])&.id,
                        piece: current_hub.revenues.find_by(id: params[:piece])&.id)
  end

  # Fiche de la pièce + les mouvements bancaires qui la soldent (#404) — miroir de
  # `ExpensesController#show`.
  def show
    return redirige_vers_react(id: @revenue.id) unless turbo_frame_request?
    load_reconciliation
  end

  def new
    # 2026-10-22 — « Dupliquer » : le formulaire part d'une copie de la pièce.
    @source = current_hub.revenues.find(params[:dupliquer]) if params[:dupliquer].present?
    # Le formulaire est le tiroir React `?piece=nouvelle` : copie, mouvement de départ et Rapprochement de retour y voyagent.
    return if redirige_vers_react(dupliquer: @source&.id, depuis: mouvement_de_depart&.id, retour: retour_react_du_rapprochement)

    @revenue = @source&.duplicata || current_hub.revenues.new(date: Date.current, status: "draft", vat_rate: "0")
    prefill_from_transaction
  end

  def create
    revenue = current_hub.revenues.create!(revenue_params)
    attach_documents(revenue)
    if (tx = reconcile_transaction)
      tx.reconcile_with!(revenue)
      return redirect_to safe_return_to || administratio_revenues_path, notice: t("flash.administratio_reconciliation.reconciled")
    end
    redirect_to administratio_revenues_path, notice: t("flash.administratio_revenues.created")
  rescue ActiveRecord::RecordInvalid => e
    @revenue = e.record
    render :new, status: :unprocessable_entity
  end

  # Le formulaire de modification est le tiroir React (`mode=modifier`) ; le panneau (Turbo Frame) reste servi.
  def edit
    redirige_vers_react(id: @revenue.id) unless turbo_frame_request?
  end

  def update
    @revenue.update!(revenue_params)
    attach_documents(@revenue)
    # 2026-11-01 — modifiée dans le panneau : la rangée et la fiche se redessinent.
    if drawer_request?
      load_reconciliation
      return render_drawer_saved(@revenue.reload, "administratio/revenues/show")
    end
    redirect_to administratio_revenues_path, notice: t("flash.administratio_revenues.updated")
  rescue ActiveRecord::RecordInvalid => e
    @revenue = e.record
    render :edit, status: :unprocessable_entity
  end

  # #389 — retirer UNE pièce jointe sans toucher aux autres.
  # Audit comptable 2026-10-20 : le justificatif quitte la pièce mais le fichier
  # est conservé, et le retrait va au journal des pièces.
  def remove_document
    @revenue.remove_document!(params[:attachment_id])
    redirect_to edit_administratio_revenue_path(@revenue), notice: t("flash.administratio_revenues.document_removed")
  end

  # Audit comptable 2026-10-20 — suppression encadrée : refusée si la pièce est
  # rapprochée, motif exigé si elle est numérotée ; tout part au journal.
  def destroy
    @revenue.deletion_reason = params[:deletion_reason]
    @revenue.destroy!
    redirect_to administratio_revenues_path, notice: t("flash.administratio_revenues.deleted")
  rescue ActiveRecord::RecordNotDestroyed => e
    redirect_to administratio_revenue_path(@revenue), alert: e.record.errors.full_messages.to_sentence
  end

  private

  def load_reconciliation
    @transactions = @revenue.reconciled_transactions.includes(:cash_account).order(:date, :id)
    @reconciled_cents = @transactions.sum { |tx| tx.amount_cents.abs }
  end

  # #389 — les justificatifs s'AJOUTENT (attach), jamais par assignation
  # `documents=` qui REMPLACE les pièces existantes (perte de données constatée
  # le 2026-07-23 : un nouvel upload évincait l'ancienne pièce).
  def attach_documents(record)
    files = Array(params.dig(:revenue, :documents)).reject(&:blank?)
    record.documents.attach(files) if files.any?
  end

  def set_revenue
    @revenue = current_hub.revenues.find(params[:id])
  end

  # ── Édition en ligne (Administratio::EditionEnLigne) ──────────────────────
  def piece_en_ligne = @revenue
  def champs_en_ligne = %w[category status received_at pole_id contact_id date name amount_excl_vat total_incl_vat vat_rate project_id payment_method]

  def rangee_locals(revenue)
    { rev: revenue, reconciled_count: reconciled_counts_for([ revenue ])[revenue.id],
      reconciled_accounts: reconciled_accounts_for([ revenue ])[revenue.id],
      poles: current_hub.poles.where(enabled: true).order(:position) }
  end

  # ── Modale TVA : créer la recette depuis un mouvement bancaire (miroir des
  # dépenses). Le TTC du relevé est saisi TVA comprise : il reste exact au cent.
  def prefill_from_transaction
    return unless (tx = reconcile_transaction)
    ttc = tx.amount_cents.abs
    @revenue.assign_attributes(
      name: tx.memo.presence || tx.counterpart.presence || "",
      status: "received", payment_method: "bank_transfer",
      date: tx.date, received_at: tx.date, vat_rate: current_hub.default_vat_rate,
      vat_included: true, total_incl_vat_cents: ttc
    )
  end

  def reconcile_transaction
    id = params[:from_transaction].presence || params[:reconcile_transaction_id].presence
    return @reconcile_transaction if defined?(@reconcile_transaction) && @reconcile_transaction
    @reconcile_transaction = id && current_hub.transactions.find_by(id: id)
  end

  def safe_return_to
    CheminInterne.sur(params[:return_to])
  end

  def set_referentials
    @structures = current_hub.structures.ordered
    @poles = current_hub.poles.where(enabled: true).order(:position)
    @contacts = current_hub.contacts.order(:organisation_name, :last_name, :first_name)
    # #387 — libellés du référentiel de catégories (datalist ; la valeur reste libre).
    @category_labels = FinanceCategory.labels_for(current_hub, "revenue")
    # Tous les projets actifs du hub (design, formations, chantiers…) : une recette
    # se ventile sur n'importe lequel, comme une dépense.
    @projects = current_hub.projects.active.where(is_template: false).includes(:pole).order(:name)
  end

  def revenue_params
    params.require(:revenue).permit(
      :name, :contact_id, :pole_id, :structure_id, :amount_excl_vat_euros, :amount_euros, :vat_included, :vat_rate, :category, :legal_rubric, :status,
      :contribution_euros, # #388 — part reversée au fonctionnement de l'ASBL
      :payment_method, :date, :received_at, :notes,
      :registration_income, # bilan Academy — inscriptions déjà comptées par leurs paiements
      lines_attributes: %i[id label amount_euros vat_rate _destroy],
      allocations_attributes: %i[id project_id amount_euros note _destroy]
    )
  end
end
