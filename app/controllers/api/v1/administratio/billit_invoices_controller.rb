module Api
  module V1
    module Administratio
      # Les factures de vente Billit à traiter (2026-10-20) — mêmes gestes que
      # l'écran Administratif › Factures Billit : lister la file (avec les
      # recettes proposées), créer la recette, ou rattacher à une recette existante.
      # Les factures d'ACHAT (Peppol, 2026-10-21) passent par les mêmes routes :
      # `direction=cost`, `convert` crée la dépense, `attach` prend `expense_id`,
      # `ignore` l'écarte (Administratif › Factures Peppol).
      class BillitInvoicesController < BaseController
        before_action :set_invoice, only: %i[show convert attach ignore]

        def index
          scope = current_hub.billit_invoices.recent
          scope = scope.where(status: params[:status]) if BillitInvoice::STATUSES.include?(params[:status])
          scope = scope.where(direction: params[:direction]) if BillitInvoice::DIRECTIONS.include?(params[:direction])
          render json: BillitInvoiceResource.new(scope.limit(200)).serialize
        end

        def show
          render json: BillitInvoiceResource.new(@invoice, params: { candidates: true }).serialize
        end

        def convert
          record = @invoice.convert!(Current.user)
          resource = @invoice.cost? ? ExpenseResource : RevenueResource
          render json: resource.new(record).serialize, status: :created
        rescue BillitInvoice::AlreadyProcessed
          render_error("already_processed", :unprocessable_content)
        rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotSaved => e
          render_error("invalid", :unprocessable_content, messages: [ e.message ])
        end

        def attach
          record = if @invoice.cost?
            current_hub.expenses.find_by(id: params[:expense_id])
          else
            current_hub.revenues.find_by(id: params[:revenue_id])
          end
          unless record
            message = @invoice.cost? ? "dépense introuvable dans ce hub" : "recette introuvable dans ce hub"
            return render_error("not_found", :not_found, messages: [ message ])
          end

          @invoice.attach_to!(record, Current.user)
          render json: BillitInvoiceResource.new(@invoice.reload).serialize
        rescue BillitInvoice::AlreadyProcessed
          render_error("already_processed", :unprocessable_content)
        rescue BillitInvoice::RevenueTaken
          render_error("revenue_taken", :unprocessable_content, messages: [ "cette pièce porte déjà une autre facture" ])
        rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotSaved => e
          render_error("invalid", :unprocessable_content, messages: [ e.message ])
        end

        # Écarter une facture déjà en compta autrement (rien n'est créé ni touché).
        def ignore
          @invoice.ignore!(Current.user)
          render json: BillitInvoiceResource.new(@invoice.reload).serialize
        rescue BillitInvoice::AlreadyProcessed
          render_error("already_processed", :unprocessable_content)
        end

        private

        def set_invoice
          @invoice = current_hub.billit_invoices.find(params[:id])
        end
      end
    end
  end
end
