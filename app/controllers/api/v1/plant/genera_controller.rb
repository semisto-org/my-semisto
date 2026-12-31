module Api
  module V1
    module Plant
      # Phase 7 — genres du catalogue Planto (lecture globale, écriture scope `planto`).
      class GeneraController < BaseController
        def index
          scope = ::Plant::Genus.alphabetical.includes(:species)
          scope = scope.where("latin_name ILIKE ?", "%#{::Plant::Genus.sanitize_sql_like(params[:q])}%") if params[:q].present?
          page, meta = paginate(scope)
          render json: { genera: ::Plant::GenusResource.new(page).serializable_hash, meta: meta }
        end

        def show
          render json: ::Plant::GenusResource.new(::Plant::Genus.find(params[:id])).serialize
        end

        def create
          genus = ::Plant::Genus.create!(record_params(::Plant::Genus))
          render json: ::Plant::GenusResource.new(genus).serialize, status: :created
        end

        def update
          genus = ::Plant::Genus.find(params[:id])
          genus.update!(record_params(::Plant::Genus))
          render json: ::Plant::GenusResource.new(genus).serialize
        end

        def destroy
          genus = ::Plant::Genus.find(params[:id])
          destroy_record!(genus, { "species" => genus.species.count })
        end
      end
    end
  end
end
