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

        def listing_json(listing) = ::Administratio::ListingVue.json(listing)

        def set_vat_return
          quarter = VatReturn::Quarter.from_key(params[:quarter]) || VatReturn.default_quarter
          structure = current_hub.structures.find_by(id: params[:structure_id]) || Structure.default_for(current_hub)
          @vat = VatReturn.new(current_hub, quarter, structure: structure)
        end
      end
    end
  end
end
