module Api
  module V1
    module Nurserio
      # Lots de stock — l'unité vendue de la pépinière. Surface d'écriture de la sync
      # externe (catalogue fournisseur → Terranova).
      #
      # INVARIANT (modèle `Nursery::StockBatch`) : `reserved_quantity` est piloté par la
      # machine d'états de `Nursery::Order`, JAMAIS par le catalogue. Une écriture qui
      # tente d'y toucher est refusée en 422 — refus explicite plutôt qu'ignorance
      # silencieuse, pour qu'une routine de sync fautive se voie tout de suite.
      class StockBatchesController < BaseController
        MAX_LIMIT = 500
        DEFAULT_LIMIT = 200

        before_action :reject_reserved_quantity!, only: %i[create update]
        before_action :reject_foreign_references!, only: %i[create update]

        def index
          scope = hub_stock_batches.kept.includes(:site, :container, :species, :variety)
          scope = scope.where(site_id: params[:site_id]) if params[:site_id].present?
          scope = scope.where(species_id: params[:species_id]) if params[:species_id].present?
          scope = scope.where(variety_id: params[:variety_id]) if params[:variety_id].present?
          scope = scope.where(available_quantity: 1..) if ActiveModel::Type::Boolean.new.cast(params[:in_stock])

          render json: ::Nursery::StockBatchResource.new(scope.order(id: :desc).limit(limit)).serialize
        end

        def show
          render json: ::Nursery::StockBatchResource.new(find_batch).serialize
        end

        def create
          batch = ::Nursery::StockBatch.new(batch_params)
          batch.save!
          render json: ::Nursery::StockBatchResource.new(batch).serialize, status: :created
        end

        def update
          batch = find_batch
          batch.update!(batch_params)
          render json: ::Nursery::StockBatchResource.new(batch).serialize
        end

        private

        def find_batch = hub_stock_batches.kept.find(params[:id])

        def limit
          return DEFAULT_LIMIT if params[:limit].blank?
          params[:limit].to_i.clamp(1, MAX_LIMIT)
        end

        # Le catalogue ne réserve pas : seule la commande le fait (invariant du modèle).
        def reject_reserved_quantity!
          return if params[:reserved_quantity].blank?

          render_error("reserved_quantity_readonly", :unprocessable_content,
                       messages: [ "reserved_quantity est piloté par les commandes (Nursery::Order), pas par le catalogue" ])
        end

        # Isolation stricte (ISC-204) : site et contenant doivent appartenir au hub
        # courant. Espèce et variété sont GLOBALES (Planto) — pas de garde hub.
        def reject_foreign_references!
          foreign = []
          foreign << :site_id if params[:site_id].present? && !hub_sites.exists?(id: params[:site_id])
          foreign << :container_id if params[:container_id].present? && !hub_containers.exists?(id: params[:container_id])
          return if foreign.empty?

          render_error("invalid", :unprocessable_content,
                       messages: foreign.map { |param| "#{param} introuvable dans ce hub" })
        end

        def batch_params
          params.permit(
            :site_id, :species_id, :variety_id, :container_id, :quantity, :available_quantity,
            :price_cents, :price_semos, :accepts_semos, :growth_stage, :status,
            :expected_availability_on, :availability_label, :sowing_date, :origin, :notes
          )
        end
      end
    end
  end
end
