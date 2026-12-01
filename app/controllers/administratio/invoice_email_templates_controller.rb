# Administratio — le MESSAGE des factures envoyées par e-mail (2026-10-29,
# Michael : « modifiable par structure et par pôle »). Une ligne par structure
# (son message général) et par pôle actif (son message propre, sinon celui de la
# structure). Éditer crée le modèle ; « revenir au message par défaut » le
# supprime.
class Administratio::InvoiceEmailTemplatesController < Administratio::BaseController
  before_action :set_scope, only: %i[edit update destroy]

  def index
    @structures = current_hub.structures.ordered
    @poles = current_hub.poles.where(enabled: true).order(:position)
    @templates = current_hub.invoice_email_templates.to_a.index_by { [ _1.structure_id, _1.pole_id ] }
  end

  def edit
    @template ||= current_hub.invoice_email_templates.new(
      structure: @structure, pole: @pole, subject: inherited&.subject || InvoiceEmailTemplate.default_subject,
      body: inherited&.body&.body&.to_html || InvoiceEmailTemplate.default_body
    )
    @preview = InvoiceEmailTemplate.render(sample_invoice, @template)
  end

  def update
    @template ||= current_hub.invoice_email_templates.new(structure: @structure, pole: @pole)
    if @template.update(params.require(:invoice_email_template).permit(:subject, :body))
      redirect_to administratio_edit_invoice_email_path(@structure, @pole), notice: t("administratio.invoice_emails.flash.saved")
    else
      @preview = InvoiceEmailTemplate.render(sample_invoice, @template)
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @template&.destroy!
    redirect_to administratio_invoice_emails_path, notice: t("administratio.invoice_emails.flash.reset")
  end

  private

  def set_scope
    @structure = current_hub.structures.find(params[:structure_id])
    @pole = current_hub.poles.find(params[:pole_id]) if params[:pole_id].present?
    @template = current_hub.invoice_email_templates.find_by(structure: @structure, pole: @pole)
  end

  # Ce qu'un pôle sans message propre hérite : le message de la structure.
  def inherited
    return nil unless @pole
    current_hub.invoice_email_templates.find_by(structure: @structure, pole: nil)
  end

  # L'aperçu : la dernière facture émise de ce périmètre, sinon une fictive.
  def sample_invoice
    scope = current_hub.sales_invoices.issued.where(structure: @structure)
    scope = scope.where(pole: @pole) if @pole
    scope.order(issued_at: :desc).first || fictive_invoice
  end

  def fictive_invoice
    invoice = current_hub.sales_invoices.new(structure: @structure, pole: @pole, title: t("administratio.invoice_emails.sample.title"),
                                             number: @structure.next_invoice_number, issue_date: Date.current,
                                             due_date: Date.current + SalesInvoice::PAYMENT_DAYS, buyer_name: t("administratio.invoice_emails.sample.client"))
    invoice.lines.build(description: invoice.title, quantity: 1, unit_price_cents: 100_000, vat_rate: "21")
    invoice.valid? # calcule les totaux
    invoice
  end
end
