module Api
  module V1
    module Administratio
      # Les factures de vente (2026-10-27) — mêmes gestes que l'écran
      # Administratif › Factures : écrire et corriger un brouillon, le supprimer,
      # l'émettre (numéro, PDF, recette). Une facture émise ne bouge plus.
      class SalesInvoicesController < BaseController
        # A9 : le tableau v1 (`Administratio::SalesInvoicesController#index`) est
        # sans pagination ; ici tout le filtre, plafonné, et `capped` le dit.
        CAP = 5_000
        class_attribute :plafond, default: CAP # abaissé par un test, jamais ailleurs
        # Le montant signé : une note de crédit se retranche (même règle que l'écran).
        SIGNE = ::Administratio::SalesInvoicesController::SIGNE
        # Ce que la cellule d'un brouillon accepte (`CHAMPS_EN_LIGNE` v1), par PATCH.
        CHAMPS_EN_LIGNE = ::Administratio::SalesInvoicesController::CHAMPS_EN_LIGNE
        LIGNE = %i[id kind status number title structure_id contact_id pole_id revenue_id credited_invoice_id
                   issue_date due_date issued_at buyer_reference prices_include_vat
                   amount_excl_vat_cents vat_cents total_incl_vat_cents created_at updated_at
                   sent_at delivery_channel delivery_status].freeze

        before_action :set_invoice, only: %i[show update destroy issue deliver mark_sent unmark_sent refresh_delivery credit_note duplicate]
        before_action :drafts_only, only: %i[update destroy]

        # GET /administratio/sales_invoices : le tableau v1. Onglets et
        # compteurs (sur la recherche, avant l'onglet), totaux sur tout le
        # filtre (les notes de crédit se retranchent), et chaque ligne sans appel
        # par ligne : client, structure, pôle, recette encaissée, envoi, verrou.
        def index
          base = current_hub.sales_invoices.search(params[:q].presence)
          counts = base.group(:status).count
          tab = params[:status].presence_in(SalesInvoice::STATUSES)
          scope = tab ? base.where(status: tab) : base
          total = scope.count
          lignes = scope.recent.includes(:contact, :structure, :revenue, :pole).limit(plafond)
          clotures = exercices_clotures

          render json: {
            sales_invoices: lignes.map { |invoice| ligne_json(invoice, clotures) },
            status: tab, counts: SalesInvoice::STATUSES.index_with { counts[_1].to_i }, count_all: counts.values.sum,
            totals: {
              count: total,
              amount_excl_vat_cents: scope.sum(Arel.sql("#{SIGNE} * sales_invoices.amount_excl_vat_cents")).to_i,
              total_incl_vat_cents: scope.sum(Arel.sql("#{SIGNE} * sales_invoices.total_incl_vat_cents")).to_i,
              issued_incl_vat_cents: scope.issued.sum(Arel.sql("#{SIGNE} * sales_invoices.total_incl_vat_cents")).to_i
            },
            cap: plafond, capped: total > plafond
          }
        end

        # La fiche du panneau v1 : la facture entière (lignes, ventilation TVA,
        # client, envoi), plus ses liens et les gestes qu'elle permet.
        def show
          clotures = exercices_clotures
          corps = SalesInvoiceResource.new(@invoice).to_h
          render json: { sales_invoice: corps.stringify_keys.merge(fiche_json(@invoice, clotures).stringify_keys) }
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
          if @invoice.draft? && (exercice = exercice_clos(@invoice.structure_id, @invoice.issue_date || Date.current))
            return render_error("fiscal_year_closed", :unprocessable_content, messages: [ message_exercice(exercice) ])
          end
          entrees = @invoice.issue_blocker_entries
          if entrees.any?
            return render_error("not_issuable", :unprocessable_content, blockers: entrees.map(&:first), messages: entrees.map(&:last))
          end

          @invoice.issue!(Current.user)
          render json: SalesInvoiceResource.new(@invoice.reload).serialize
        rescue SalesInvoice::NotIssuable => e
          render_error("not_issuable", :unprocessable_content, messages: e.reasons)
        end

        # Une note de crédit en brouillon, qui reprend la facture émise.
        def credit_note
          unless @invoice.issued? && !@invoice.credit_note?
            return render_error("not_creditable", :unprocessable_content, reason: (@invoice.credit_note? ? "credit_note" : "draft"),
                                                                           messages: [ "seule une facture émise se crédite" ])
          end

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
          return render_error("invoice_not_issued", :unprocessable_content) unless @invoice.issued?
          if @invoice.sent? && @invoice.delivery_channel != "manual"
            return render_error("already_sent", :unprocessable_content, delivery_channel: @invoice.delivery_channel)
          end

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

        # Une ligne du tableau v1 (`sales_invoices/_rangee`), sans appel par
        # ligne : tout vient des colonnes et des associations préchargées.
        def ligne_json(invoice, clotures)
          signe = invoice.credit_note? ? -1 : 1
          invoice.slice(*LIGNE).to_h.merge(
            label: invoice.label, reference: invoice.reference,
            buyer_name: invoice.buyer[:name],
            structure: invoice.structure && { id: invoice.structure.id, name: invoice.structure.name },
            pole: invoice.pole && { id: invoice.pole.id, name: invoice.pole.name },
            signed_total_incl_vat_cents: signe * invoice.total_incl_vat_cents.to_i,
            sent: invoice.sent?, received: invoice.revenue&.received? || false,
            fiscal_locked: verrouillee?(invoice, clotures),
            edit_fields: invoice.draft? ? CHAMPS_EN_LIGNE : []
          )
        end

        # Les liens et les gestes de la fiche. Le PDF reste servi par Rails :
        # `pdf_path` (aperçu du brouillon ou fichier de l'émission), même session.
        def fiche_json(invoice, clotures)
          routes = Rails.application.routes.url_helpers
          verrou = verrouillee?(invoice, clotures)
          date_emission = invoice.issue_date || Date.current
          exercice = invoice.draft? && exercice_clos(invoice.structure_id, date_emission)
          bloquants = invoice.draft? ? invoice.issue_blocker_entries.map(&:first) : []
          bloquants += [ "fiscal_year_closed" ] if exercice
          envoi = SalesInvoiceDelivery.new(invoice)
          envoi_bloquants = invoice.issued? ? envoi.blocker_entries.map(&:first) : []
          {
            reference: invoice.reference,
            structure: invoice.structure && { id: invoice.structure.id, name: invoice.structure.name },
            pole: invoice.pole && { id: invoice.pole.id, name: invoice.pole.name },
            contact: invoice.contact && { id: invoice.contact.id, name: invoice.contact.display_name },
            revenue: invoice.revenue && { id: invoice.revenue.id, name: invoice.revenue.name, received: invoice.revenue.received?,
                                          url: routes.administratio_revenue_path(invoice.revenue) },
            credited_invoice: invoice.credited_invoice && { id: invoice.credited_invoice.id, label: invoice.credited_invoice.label },
            credit_notes: invoice.credit_notes.map { |n| { id: n.id, label: n.label, status: n.status, total_incl_vat_cents: n.total_incl_vat_cents } },
            creditable_cents: (invoice.creditable_cents if invoice.issued? && !invoice.credit_note?),
            issue_blocker_codes: bloquants,
            # Le panneau d'envoi v1 : qui a envoyé, dernier relevé Recommand,
            # e-mail direct (particulier sans n° d'entreprise) ou Recommand.
            send_blocker_codes: envoi_bloquants,
            sent_by: invoice.sent_by && { id: invoice.sent_by.id, name: invoice.sent_by.full_name },
            delivery_checked_at: invoice.delivery_checked_at,
            direct_email: envoi.direct_email?,
            pdf_path: routes.pdf_administratio_sales_invoice_path(invoice),
            fiscal_locked: verrou,
            edit_fields: invoice.draft? ? CHAMPS_EN_LIGNE : [],
            actions: {
              update: invoice.draft?, destroy: invoice.draft?, issue: invoice.draft? && bloquants.empty?,
              credit_note: invoice.issued? && !invoice.credit_note?, duplicate: !invoice.credit_note?,
              mark_sent: invoice.issued? && (!invoice.sent? || invoice.delivery_channel == "manual"),
              unmark_sent: invoice.delivery_channel == "manual",
              deliver: invoice.issued? && envoi_bloquants.empty?,
              refresh_delivery: invoice.recommand_document_id.present?
            }
          }
        end

        # Émise dans un exercice clôturé de sa structure : sa recette est figée.
        def verrouillee?(invoice, clotures)
          invoice.issued? && invoice.issue_date.present? &&
            clotures.fetch(invoice.structure_id, []).any? { |r| r.cover?(invoice.issue_date) }
        end

        def exercice_clos(structure_id, date) = FiscalYear.closed_covering(structure_id, date)

        def message_exercice(exercice)
          I18n.t("activerecord.errors.messages.fiscal_year_closed", label: exercice.label, structure: exercice.structure.name,
                                                                     default: "#{exercice.label} : exercice clôturé")
        end

        # Les exercices clôturés du hub, par structure, lus une fois par requête.
        def exercices_clotures
          current_hub.fiscal_years.closed.pluck(:structure_id, :starts_on, :ends_on)
                     .group_by(&:first).transform_values { |l| l.map { |_, du, au| du..au } }
        end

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
