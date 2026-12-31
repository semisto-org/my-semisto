# Administratio — les FACTURES D'ACHAT reçues par Peppol (Recommand.eu), à
# traiter (Michael, 2026-10-21 : « un bouton Récupérer les factures Peppol pour
# traiter les nouvelles : soit les transformer en dépenses, soit assigner une
# facture à une dépense existante pour qu'on ait le justificatif (PDF) »).
#
# Même écran à deux volets que les factures de vente : la file à gauche, la
# facture choisie à droite avec son PDF, les dépenses qui lui ressemblent (notées
# comme au Rapprochement), et les gestes — rattacher, créer la dépense, écarter.
#
# `recover` relève la boîte Recommand tout de suite (le job le fait chaque
# heure) : la personne l'a demandé d'un clic et attend la réponse. Une panne se
# dit dans un message, sans rien casser. Billit est retiré depuis le 2026-10-29.
class Administratio::PeppolInvoicesController < Administratio::BaseController
  VIEWS = %w[a_traiter traitees].freeze

  before_action :set_invoice, only: %i[convert attach ignore restore]

  # La boîte est en React (`/app/administration/peppol`) : mêmes vues, mêmes gestes. La
  # facture ouverte est une facture à traiter DU HUB ; une autre ne s'emporte pas.
  def index
    view = params[:vue].presence_in(VIEWS)
    invoice = current_hub.billit_invoices.cost.pending.find_by(id: params[:facture])&.id unless view == "traitees"
    redirects_to_react(view: (view if view == "traitees"), invoice: invoice)
  end

  # « Récupérer les factures Peppol » — relève la boîte Recommand maintenant
  # (`Administratio::PeppolStatement`, commun avec l'API de l'écran v2).
  def recover
    statement = Administratio::PeppolStatement.call(current_hub)
    if statement.state == :non_configure
      redirect_to administratio_peppol_invoices_path, alert: statement.message
    else
      redirect_to administratio_peppol_invoices_path, notice: statement.message
    end
  end

  # « Créer la dépense » — puis la fiche à compléter (pôle, catégorie, projet).
  def convert
    expense = @invoice.convert!(Current.user)
    redirect_to edit_administratio_expense_path(expense), notice: t("flash.administratio_peppol_invoices.converted")
  rescue BillitInvoice::AlreadyProcessed, ActiveRecord::RecordInvalid, ActiveRecord::RecordNotSaved => e
    refusal(e)
  end

  # « Rattacher » à une dépense existante du hub.
  def attach
    expense = current_hub.expenses.find(params[:expense_id])
    @invoice.attach_to!(expense, Current.user)
    redirect_to administratio_peppol_invoices_path, notice: t("flash.administratio_peppol_invoices.attached", expense: expense.name)
  rescue BillitInvoice::AlreadyProcessed, BillitInvoice::RevenueTaken, ActiveRecord::RecordInvalid, ActiveRecord::RecordNotSaved => e
    refusal(e)
  end

  # « Écarter » — déjà en compta autrement ; revient d'un geste (`restore`).
  def ignore
    @invoice.ignore!(Current.user)
    redirect_to administratio_peppol_invoices_path, notice: t("flash.administratio_peppol_invoices.ignored")
  rescue BillitInvoice::AlreadyProcessed => e
    refusal(e)
  end

  def restore
    @invoice.restore!
    redirect_to administratio_peppol_invoices_path(facture: @invoice.id), notice: t("flash.administratio_peppol_invoices.restored")
  rescue BillitInvoice::AlreadyProcessed => e
    refusal(e)
  end

  private

  def set_invoice
    @invoice = current_hub.billit_invoices.cost.find(params[:id])
  end

  def refusal(error)
    key = case error
    when BillitInvoice::AlreadyProcessed then "already_processed"
    when BillitInvoice::RevenueTaken then "expense_taken"
    else "invalid"
    end
    redirect_to administratio_peppol_invoices_path(facture: @invoice.id),
                alert: t("flash.administratio_peppol_invoices.#{key}", message: error.message)
  end
end
