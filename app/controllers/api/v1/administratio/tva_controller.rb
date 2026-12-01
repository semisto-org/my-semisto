module Api
  module V1
    module Administratio
      # TVA (audit comptable 2026-10-20, priorité 5) — la déclaration d'un
      # trimestre comme l'écran TVA la calcule (grilles, solde, contrôles, dépôt
      # inscrit), et son fichier pour Intervat ; le listing clients annuel.
      class TvaController < BaseController
        before_action :set_vat_return

        # GET /administratio/vat[?quarter=2026-T3&structure_id=]
        def show
          render json: { vat_return: VatReturnResource.new(@vat).serializable_hash }
        end

        # GET /administratio/vat/intervat[?quarter=&structure_id=&restitution=1&payment=1]
        def intervat
          export = VatReturnIntervat.new(@vat, restitution: params[:restitution] == "1", payment_form: params[:payment] == "1")
          return render_error("not_ready", :unprocessable_content, missing: export.missing.map(&:to_s)) unless export.ready?
          send_data export.to_xml, filename: export.filename, type: "application/xml", disposition: "attachment"
        end

        # GET /administratio/vat/listing[?year=2025&structure_id=]
        def listing
          render json: { client_listing: listing_json(client_listing) }
        end

        # GET /administratio/vat/listing/xml[?year=&structure_id=]
        def listing_xml
          listing = client_listing
          return render_error("not_ready", :unprocessable_content, blockers: listing.blockers.map(&:to_s)) unless listing.ready?
          send_data listing.to_xml, filename: listing.filename, type: "application/xml", disposition: "attachment"
        end

        private

        def client_listing
          ClientListing.new(current_hub, params[:year].presence || ClientListing.default_year, structure: @vat.structure)
        end

        def listing_json(listing)
          client = ->(c) { { vat_number: c.vat_number, name: c.name, contact_id: c.contact&.id, turnover_cents: c.turnover_cents,
                             vat_cents: c.vat_cents, revenue_ids: c.revenues.map(&:id) } }
          {
            year: listing.year, structure_id: listing.structure&.id, due_on: listing.due_on.iso8601,
            nihil: listing.nihil?, turnover_sum_cents: listing.turnover_sum, vat_sum_cents: listing.vat_sum,
            clients: listing.clients.map(&client), below_threshold: listing.below_threshold.map(&client),
            missing: listing.missing.map { |m| { label: m.label, contact_id: m.contact&.id, turnover_cents: m.turnover_cents,
                                                  revenue_ids: m.revenues.map(&:id) } },
            ready: listing.ready?, blockers: listing.blockers.map(&:to_s)
          }
        end

        def set_vat_return
          quarter = VatReturn::Quarter.from_key(params[:quarter]) || VatReturn.default_quarter
          structure = current_hub.structures.find_by(id: params[:structure_id]) || Structure.default_for(current_hub)
          @vat = VatReturn.new(current_hub, quarter, structure: structure)
        end
      end
    end
  end
end
