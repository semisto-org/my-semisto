module Api
  module V1
    # v2 : le message des factures envoyées par e-mail, en React
    # (`/app/administration/invoice-templates`), par structure et par pôle. Le
    # jumeau de `Administratio::InvoiceEmailTemplatesController` (v1) : une ligne
    # par structure (son message général) et par pôle actif (son message propre,
    # sinon celui de la structure). Écrire crée le modèle ; « Revenir au message
    # par défaut » le supprime. L'aperçu est celui de la v1 : la dernière facture
    # émise du périmètre, sinon une facture fictive.
    #
    # Écrire un modèle règle ce qui part aux clients : `require_screen!`, et
    # refusé pendant une prise d'identité. Tout se cherche dans `current_hub`.
    class MyAdministrationInvoiceTemplatesController < Administratio::BaseController
      include ::Administratio::ScreenV2

      before_action :require_screen_access!, only: %i[upsert destroy]
      before_action :refuse_impersonating!, only: %i[upsert destroy]

      def index
        structures = current_hub.structures.ordered
        poles = current_hub.poles.where(enabled: true).order(:position)
        templates = current_hub.invoice_email_templates.includes(:rich_text_body).index_by { [ _1.structure_id, _1.pole_id ] }
        render json: { administratif_modeles_factures: cadre(requested_structure, requested_fiscal_year).merge(
          structures: structures.map do |s|
            { id: s.id, nom: s.name, modele: template_json(templates[[ s.id, nil ]]),
              poles: poles.map { |p| { id: p.id, nom: p.label, modele: template_json(templates[[ s.id, p.id ]]) } } }
          end,
          defaut: { subject: InvoiceEmailTemplate.default_subject, body: InvoiceEmailTemplate.default_body },
          variables: InvoiceEmailTemplate::VARIABLES
        ) }
      end

      # Le message d'un périmètre tel qu'il part : le sien, sinon celui dont il
      # hérite (le pôle prend celui de la structure), sinon le texte par défaut ;
      # et son aperçu sur une facture type.
      def show
        structure, pole = perimetre
        own = current_hub.invoice_email_templates.find_by(structure: structure, pole: pole)
        inherited = pole && current_hub.invoice_email_templates.find_by(structure: structure, pole: nil)
        source = own || inherited
        render json: { modele: {
          structure_id: structure.id, pole_id: pole&.id, propre: own.present?,
          subject: source&.subject || InvoiceEmailTemplate.default_subject,
          body: source&.body&.body&.to_html || InvoiceEmailTemplate.default_body,
          apercu: apercu(structure, pole, own || InvoiceEmailTemplate.new(subject: source&.subject || InvoiceEmailTemplate.default_subject,
                                                                              body: source&.body&.body&.to_html || InvoiceEmailTemplate.default_body))
        } }
      end

      # L'aperçu d'un texte pas encore enregistré.
      def text_preview
        structure, pole = perimetre
        template = InvoiceEmailTemplate.new(subject: params[:subject].to_s, body: params[:body].to_s)
        render json: { apercu: apercu(structure, pole, template) }
      end

      def upsert
        structure, pole = perimetre
        template = current_hub.invoice_email_templates.find_by(structure: structure, pole: pole) ||
                 current_hub.invoice_email_templates.new(structure: structure, pole: pole)
        if template.update(subject: params[:subject], body: params[:body])
          render json: { modele: template_json(template) }
        else
          render_error("invalid", :unprocessable_content, messages: template.errors.full_messages, champs: template.errors.to_hash.transform_keys(&:to_s))
        end
      end

      def destroy
        structure, pole = perimetre
        current_hub.invoice_email_templates.find_by(structure: structure, pole: pole)&.destroy!
        head :no_content
      end

      private

      def require_screen_access! = require_screen!

      def refuse_impersonating!
        return if performed? || Current.impersonation.nil?
        render_error("impersonation_refused", :forbidden, message: I18n.t("administratio.sales_invoices.impersonation_refused"))
      end

      # La structure et le pôle du hub courant : une autre est un 404.
      def perimetre
        structure = current_hub.structures.find(params.require(:structure_id))
        pole = current_hub.poles.find(params[:pole_id]) if params[:pole_id].present?
        [ structure, pole ]
      end

      def template_json(template)
        template && { id: template.id, subject: template.subject, body: template.body&.body&.to_html.to_s, updated_at: template.updated_at }
      end

      def apercu(structure, pole, template)
        invoice = exemple(structure, pole)
        render = InvoiceEmailTemplate.render(invoice, template)
        { subject: render[:subject], html: render[:html], facture: invoice.persisted? ? invoice.label : nil }
      end

      # La dernière facture émise du périmètre, sinon une fictive (comme la v1).
      def exemple(structure, pole)
        scope = current_hub.sales_invoices.issued.where(structure: structure)
        scope = scope.where(pole: pole) if pole
        scope.order(issued_at: :desc).first || fictitious(structure, pole)
      end

      def fictitious(structure, pole)
        invoice = current_hub.sales_invoices.new(structure: structure, pole: pole, title: I18n.t("administratio.invoice_emails.sample.title"),
                                                 number: structure.next_invoice_number, issue_date: Date.current,
                                                 due_date: Date.current + SalesInvoice::PAYMENT_DAYS, buyer_name: I18n.t("administratio.invoice_emails.sample.client"))
        invoice.lines.build(description: invoice.title, quantity: 1, unit_price_cents: 100_000, vat_rate: "21")
        invoice.valid? # calcule les totaux
        invoice
      end
    end
  end
end
