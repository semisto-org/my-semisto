module Api
  module V1
    module Administratio
      # Les factures de vente (2026-10-27) — mêmes gestes que l'écran
      # Administratif › Factures : écrire et corriger un brouillon, le supprimer,
      # l'émettre (numéro, PDF, recette). Une facture émise ne bouge plus.
      class SalesInvoicesController < BaseController
        before_action :set_invoice, only: %i[show update destroy issue deliver mark_sent unmark_sent refresh_delivery credit_note duplicate]
        before_action :drafts_only, only: %i[update destroy]

        def index
          scope = current_hub.sales_invoices.recent.includes(:lines, :contact)
          scope = scope.where(status: params[:status]) if SalesInvoice::STATUSES.include?(params[:status])
          scope = scope.search(params[:q]) if params[:q].present?
          render json: SalesInvoiceResource.new(scope.limit(200)).serialize
        end

        def show
          render json: SalesInvoiceResource.new(@invoice).serialize
        end

        def create
          invoice = current_hub.sales_invoices.new(created_by: Current.user)
          if (revenue_id = params[:from_revenue_id]).present?
            revenue = current_hub.revenues.find_by(id: revenue_id)
            return render_error("not_found", :not_found, messages: [ "recette introuvable dans ce hub" ]) unless revenue
            invoice.prefill_from(revenue)
          end
          invoice.assign_attributes(invoice_params)
          if invoice.save
            render json: SalesInvoiceResource.new(invoice).serialize, status: :created
          else
            render_error("invalid", :unprocessable_content, messages: invoice.errors.full_messages)
          end
        end

        def update
          if @invoice.update(invoice_params)
            render json: SalesInvoiceResource.new(@invoice).serialize
          else
            render_error("invalid", :unprocessable_content, messages: @invoice.errors.full_messages)
          end
        end

        def destroy
          @invoice.destroy!
          head :no_content
        end

        def issue
          @invoice.issue!(Current.user)
          render json: SalesInvoiceResource.new(@invoice.reload).serialize
        rescue SalesInvoice::NotIssuable => e
          render_error("not_issuable", :unprocessable_content, messages: e.reasons)
        end

        # Une note de crédit en brouillon, qui reprend la facture émise.
        def credit_note
          return render_error("not_creditable", :unprocessable_content, messages: [ "seule une facture émise se crédite" ]) unless @invoice.issued? && !@invoice.credit_note?

          note = @invoice.build_credit_note(Current.user)
          note.save!
          render json: SalesInvoiceResource.new(note).serialize, status: :created
        end

        # 2026-11-27 — un brouillon neuf qui reprend client, objet et lignes.
        def duplicate
          return render_error("not_duplicable", :unprocessable_content, messages: [ "une note de crédit ne se duplique pas" ]) if @invoice.credit_note?

          copy = @invoice.duplicata(Current.user)
          copy.save!
          render json: SalesInvoiceResource.new(copy).serialize, status: :created
        end

        # 2026-12-02 : les acomptes qu'on peut déduire pour un client (parité avec
        # le panneau « Déduire un acompte » de l'écran) : ses recettes non brouillon,
        # chacune avec ses lignes `kind: "advance"` prêtes à poser dans `lines`.
        def advances
          except = current_hub.sales_invoices.find_by(id: params[:invoice_id])&.revenue_id
          incl = ActiveModel::Type::Boolean.new.cast(params[:prices_include_vat])
          candidats = SalesInvoice.advance_candidates(current_hub, params[:contact_id], except_revenue_id: except)
          restes = SalesInvoice.advance_remaining(candidats)
          list = candidats.map do |revenue|
            { id: revenue.id, name: revenue.name, date: revenue.date&.iso8601, total_incl_vat_cents: revenue.total_incl_vat_cents,
              lines: SalesInvoice.advance_lines_for(revenue, prices_include_vat: incl, restes: restes) }
          end
          render json: { advances: list }
        end

        # Envoi au client : Recommand.eu (Peppol, ou email), ou email direct de My Semisto pour un particulier.
        def deliver
          SalesInvoiceDelivery.new(@invoice).deliver!(Current.user)
          render json: SalesInvoiceResource.new(@invoice.reload).serialize
        rescue SalesInvoiceDelivery::NotSendable => e
          render_error("not_sendable", :unprocessable_content, messages: e.reasons)
        rescue RecommandClient::Error => e
          render_error("recommand_error", :bad_gateway, messages: [ e.message, *e.details ])
        rescue SalesInvoiceDelivery::EmailFailed => e
          render_error("email_error", :bad_gateway, messages: [ e.message ])
        end

        # 2026-11-27 — envoyée au client hors My Semisto (`sent_on`, défaut aujourd'hui).
        def mark_sent
          SalesInvoiceDelivery.new(@invoice).mark_sent_manually!(Current.user, on: params[:sent_on].presence || Date.current)
          render json: SalesInvoiceResource.new(@invoice.reload).serialize
        rescue SalesInvoiceDelivery::NotSendable => e
          render_error("not_markable", :unprocessable_content, messages: e.reasons)
        rescue SalesInvoiceDelivery::InvalidManualDate
          render_error("invalid_date", :unprocessable_content, messages: [ I18n.t("administratio.sales_invoices.delivery.flash.invalid_date") ])
        end

        def unmark_sent
          SalesInvoiceDelivery.new(@invoice).unmark_sent_manually!
          render json: SalesInvoiceResource.new(@invoice.reload).serialize
        rescue SalesInvoiceDelivery::NotSendable => e
          render_error("not_manual", :unprocessable_content, messages: e.reasons)
        end

        def refresh_delivery
          SalesInvoiceDelivery.new(@invoice).refresh!
          render json: SalesInvoiceResource.new(@invoice.reload).serialize
        rescue RecommandClient::Error, ArgumentError => e
          render_error("recommand_error", :bad_gateway, messages: [ e.message ])
        end

        private

        def set_invoice
          @invoice = current_hub.sales_invoices.find_by(id: params[:id])
          render_not_found unless @invoice
        end

        def drafts_only
          render_error("issued_invoice_frozen", :unprocessable_content) unless @invoice.draft?
        end

        # Les lignes : `lines` (tableau) ou `lines_attributes` ; un prix en cents
        # (`unit_price_cents`) ou en euros (`unit_price_euros`).
        def invoice_params
          raw = params[:sales_invoice].present? && !params.key?(:title) ? params.require(:sales_invoice) : params
          permitted = raw.permit(:title, :structure_id, :contact_id, :pole_id, :issue_date, :due_date, :buyer_reference, :note, :prices_include_vat,
                                 lines: %i[id kind description quantity unit_price_cents unit_price_euros vat_rate position advance_revenue_id _destroy],
                                 lines_attributes: %i[id kind description quantity unit_price_cents unit_price_euros vat_rate position advance_revenue_id _destroy])
          lines = permitted.delete(:lines)
          permitted[:lines_attributes] = lines if lines
          %i[structure_id contact_id pole_id].each do |key|
            next if permitted[key].blank?
            scope = { structure_id: current_hub.structures, contact_id: current_hub.contacts, pole_id: current_hub.poles }[key]
            permitted.delete(key) unless scope.exists?(id: permitted[key])
          end
          permitted
        end
      end
    end
  end
end
