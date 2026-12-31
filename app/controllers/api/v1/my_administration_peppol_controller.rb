module Api
  module V1
    # v2 (A11) : les factures d'achat reçues par Peppol, à traiter
    # (`/app/administration/peppol`), jumelles de l'écran v1
    # `Administratio::PeppolInvoicesController` : la file et ses deux vues, la
    # fiche d'une facture (propositions, recherche), et les mêmes gestes :
    # créer la dépense, la rattacher à une dépense existante, l'écarter, la
    # remettre à traiter, relever la boîte Recommand.
    #
    # La garde est celle de la lentille (scope `administratio`, jeton ∩ grant
    # dans ce hub), comme en v1 : tout porteur de la lentille traite la file.
    # Seules les factures d'ACHAT (`cost`) du hub courant sont lues : une autre
    # direction ou un autre hub donnent 404. Les refus de la pièce (exercice
    # clôturé : 422 `fiscal_year_closed`) passent par `render_invalid`.
    class MyAdministrationPeppolController < MyAdministrationController
      before_action :set_invoice, only: %i[record_sheet create attach dismiss put_back]

      rescue_from BillitInvoice::AlreadyProcessed do
        render_error("already_processed", :unprocessable_content, messages: [ I18n.t("flash.administratio_peppol_invoices.already_processed") ])
      end
      rescue_from BillitInvoice::RevenueTaken do
        render_error("expense_taken", :unprocessable_content, messages: [ I18n.t("flash.administratio_peppol_invoices.expense_taken") ])
      end
      rescue_from ActiveRecord::RecordNotSaved do |e|
        render_error("invalid", :unprocessable_content, messages: [ e.message ])
      end

      # GET /my/administration/peppol?view=to_process|processed
      def show
        frame = ::Administratio::HomeView.new(hub: current_hub, user: Current.user, structure: requested_structure, year: requested_fiscal_year).framed
        render json: { administration_peppol: frame.merge(view.as_json) }
      end

      # GET /my/administration/peppol/:id?q= : la fiche du tiroir.
      def record_sheet
        render json: { invoice: view.record_sheet(@invoice, q: params[:q]) }
      end

      # POST /my/administration/peppol/fetch : « Récupérer les factures Peppol ».
      def record
        statement = ::Administratio::PeppolStatement.call(current_hub)
        case statement.state
        when :non_configure then render_error("recommand_not_configured", :unprocessable_content, messages: [ statement.message ])
        when :injoignable then render_error("recommand_unreachable", :bad_gateway, messages: [ statement.message ])
        else
          render json: { statement: { fetched: statement.fetched, errors: statement.errors, message: statement.message,
                                   to_process: current_hub.billit_invoices.cost.pending.count } }
        end
      end

      # POST /my/administration/peppol/:id/create : la dépense, aux montants et
      # aux taux de la facture, avec son PDF ; puis la fiche à compléter.
      def create
        expense = @invoice.convert!(Current.user)
        render json: { invoice: view.record_sheet(@invoice.reload), expense: expense(expense),
                       message: I18n.t("flash.administratio_peppol_invoices.converted") }, status: :created
      end

      # POST /my/administration/peppol/:id/attach {expense_id} : une dépense du hub.
      def attach
        expense = current_hub.expenses.find(params.require(:expense_id))
        @invoice.attach_to!(expense, Current.user)
        render json: { invoice: view.record_sheet(@invoice.reload), expense: expense(expense),
                       message: I18n.t("flash.administratio_peppol_invoices.attached", expense: expense.name) }
      end

      # POST /my/administration/peppol/:id/dismiss : déjà en compta autrement.
      def dismiss
        @invoice.ignore!(Current.user)
        render json: { invoice: view.record_sheet(@invoice.reload), message: I18n.t("flash.administratio_peppol_invoices.ignored") }
      end

      # POST /my/administration/peppol/:id/restore : une facture écartée revient dans la file.
      def put_back
        @invoice.restore!
        render json: { invoice: view.record_sheet(@invoice.reload), message: I18n.t("flash.administratio_peppol_invoices.restored") }
      end

      private

      def view = (@view ||= ::Administratio::PeppolView.new(hub: current_hub, user: Current.user, view: params[:view]))

      def set_invoice
        @invoice = current_hub.billit_invoices.cost.find(params[:id])
      end

      def expense(expense)
        { id: expense.id, name: expense.name, url: "/app/administration/expenses?#{{ fiscal_year: expense.invoice_date&.year, record: expense.id }.compact.to_query}" }
      end
    end
  end
end
