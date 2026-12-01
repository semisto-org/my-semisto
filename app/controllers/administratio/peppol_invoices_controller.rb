# Administratio — les FACTURES D'ACHAT reçues par Peppol (Recommand.eu), à
# traiter (Michael, 2026-10-21 : « un bouton Récupérer les factures Peppol pour
# traiter les nouvelles : soit les transformer en dépenses, soit assigner une
# facture à une dépense existante pour qu'on ait le justificatif (PDF) »).
#
# Même écran à deux volets que les factures de vente : la file à gauche, la
# facture choisie à droite avec son PDF, les dépenses qui lui ressemblent (notées
# comme au Rapprochement), et les gestes — rattacher, créer la dépense, écarter.
#
# `recuperer` relève la boîte Recommand tout de suite (le job le fait chaque
# heure) : la personne l'a demandé d'un clic et attend la réponse. Une panne se
# dit dans un message, sans rien casser. Billit est retiré depuis le 2026-10-29.
class Administratio::PeppolInvoicesController < Administratio::BaseController
  VUES = %w[a_traiter traitees].freeze
  ERREURS_RESEAU = [ RecommandClient::Error, SocketError, Timeout::Error, IOError, SystemCallError,
                     Net::OpenTimeout, Net::ReadTimeout, OpenSSL::SSL::SSLError ].freeze

  before_action :set_invoice, only: %i[convert attach ignore restore]

  def index
    @vue = params[:vue].presence_in(VUES) || "a_traiter"
    invoices = current_hub.billit_invoices.cost
    @count_pending = invoices.pending.count
    @count_processed = invoices.processed.count

    if @vue == "traitees"
      @rows = paginate(invoices.processed.order(processed_at: :desc, id: :desc).includes(:expense, :processed_by))
    else
      @file = invoices.pending.recent.with_attached_document.to_a
      @selected = @file.detect { |i| i.id.to_s == params[:facture].to_s } || @file.first
      if @selected
        @propositions = @selected.propositions
        @query = params[:q].to_s.strip.presence
        @resultats = @selected.search_candidates(@query)
      end
    end
  end

  # « Récupérer les factures Peppol » — relève la boîte Recommand maintenant.
  def recuperer
    message = recuperer_recommand
    if message
      redirect_to administratio_peppol_invoices_path, notice: message
    else
      redirect_to administratio_peppol_invoices_path, alert: t("flash.administratio_peppol_invoices.non_configure")
    end
  end

  # « Créer la dépense » — puis la fiche à compléter (pôle, catégorie, projet).
  def convert
    expense = @invoice.convert!(Current.user)
    redirect_to edit_administratio_expense_path(expense), notice: t("flash.administratio_peppol_invoices.converted")
  rescue BillitInvoice::AlreadyProcessed, ActiveRecord::RecordInvalid, ActiveRecord::RecordNotSaved => e
    refus(e)
  end

  # « Rattacher » à une dépense existante du hub.
  def attach
    expense = current_hub.expenses.find(params[:expense_id])
    @invoice.attach_to!(expense, Current.user)
    redirect_to administratio_peppol_invoices_path, notice: t("flash.administratio_peppol_invoices.attached", expense: expense.name)
  rescue BillitInvoice::AlreadyProcessed, BillitInvoice::RevenueTaken, ActiveRecord::RecordInvalid, ActiveRecord::RecordNotSaved => e
    refus(e)
  end

  # « Écarter » — déjà en compta autrement ; revient d'un geste (`restore`).
  def ignore
    @invoice.ignore!(Current.user)
    redirect_to administratio_peppol_invoices_path, notice: t("flash.administratio_peppol_invoices.ignored")
  rescue BillitInvoice::AlreadyProcessed => e
    refus(e)
  end

  def restore
    @invoice.restore!
    redirect_to administratio_peppol_invoices_path(facture: @invoice.id), notice: t("flash.administratio_peppol_invoices.restored")
  rescue BillitInvoice::AlreadyProcessed => e
    refus(e)
  end

  private

  # La boîte Recommand de la structure par défaut du hub : un message, ou nil
  # quand Recommand n'est pas configuré.
  def recuperer_recommand
    return nil unless RecommandConfig.configured?

    structure = Structure.default_for(current_hub)
    company_id = SalesInvoiceDelivery.company_id_for(structure)
    return nil if company_id.blank?

    report = RecommandInbox.sync!(hub: current_hub, client: RecommandClient.from_config(company_id: company_id))
    message = t("flash.administratio_peppol_invoices.recommand_recuperees", count: report.staged.size)
    message += " #{t("flash.administratio_peppol_invoices.erreurs", count: report.errors.size)}" if report.errors.any?
    message
  rescue *ERREURS_RESEAU => e
    Rails.logger.warn("[recommand] boîte de réception illisible : #{e.class} #{e.message}")
    t("flash.administratio_peppol_invoices.recommand_injoignable")
  end

  def set_invoice
    @invoice = current_hub.billit_invoices.cost.find(params[:id])
  end

  def refus(error)
    cle = case error
    when BillitInvoice::AlreadyProcessed then "already_processed"
    when BillitInvoice::RevenueTaken then "expense_taken"
    else "invalid"
    end
    redirect_to administratio_peppol_invoices_path(facture: @invoice.id),
                alert: t("flash.administratio_peppol_invoices.#{cle}", message: error.message)
  end
end
