module Api
  module V1
    module Plant
      # Phase 7 — variétés du catalogue Planto (lecture globale, écriture scope `planto`).
      # `?species_id=` filtre.
      class VarietiesController < BaseController
        def index
          scope = ::Plant::Variety.alphabetical
          scope = scope.where(species_id: params[:species_id]) if params[:species_id].present?
          page, meta = paginate(scope)
          render json: { varieties: ::Plant::VarietyResource.new(page).serializable_hash, meta: meta }
        end

        def show
          render json: ::Plant::VarietyResource.new(::Plant::Variety.find(params[:id])).serialize
        end

        def create
          variety = ::Plant::Variety.create!(record_params(::Plant::Variety))
          render json: ::Plant::VarietyResource.new(variety).serialize, status: :created
        end

        def update
          variety = ::Plant::Variety.find(params[:id])
          variety.update!(record_params(::Plant::Variety))
          render json: ::Plant::VarietyResource.new(variety).serialize
        end

        def destroy
          variety = ::Plant::Variety.find(params[:id])
          destroy_record!(variety, { "stock" => ::Nursery::StockBatch.where(variety_id: variety.id).count })
        end
      end
    end
  end
end
