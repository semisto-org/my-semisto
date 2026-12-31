module Api
  module V1
    module Plant
      # Phase 7 — espèces du catalogue Planto (lecture globale, écriture scope `planto`).
      # `?genus_id=` et `?q=` filtrent (mêmes scopes que la grille web).
      #
      # L'ILLUSTRATION (`silhouette_illustration`, ActiveStorage) s'attache en multipart
      # au POST comme au PATCH : c'est la porte d'entrée du skill d'illustration botanique.
      class SpeciesController < BaseController
        def index
          scope = ::Plant::Species.alphabetical.includes(:varieties)
          scope = scope.where(genus_id: params[:genus_id]) if params[:genus_id].present?
          scope = scope.matching(params[:q]) if params[:q].present?
          page, meta = paginate(scope)
          page = page.to_a
          usage = ::Plant::SpeciesUsage.for(page.map(&:id))
          render json: { species: ::Plant::SpeciesResource.new(page, params: { usage: usage }).serializable_hash, meta: meta }
        end

        def show
          render json: ::Plant::SpeciesResource.new(::Plant::Species.find(params[:id])).serialize
        end

        def create
          species = ::Plant::Species.new(record_params(::Plant::Species))
          attach_illustration(species)
          species.save!
          render json: ::Plant::SpeciesResource.new(species).serialize, status: :created
        end

        def update
          species = ::Plant::Species.find(params[:id])
          species.update!(record_params(::Plant::Species))
          attach_illustration(species)
          render json: ::Plant::SpeciesResource.new(species).serialize
        end

        def destroy
          species = ::Plant::Species.find(params[:id])
          destroy_record!(species, {
            "palettes"  => ::Plant::PaletteEntry.where(species_id: species.id).count,
            "varieties" => species.varieties.count,
            "stock"     => ::Nursery::StockBatch.where(species_id: species.id).count
          })
        end

        private

        def attach_illustration(species)
          return if params[:silhouette_illustration].blank?
          species.silhouette_illustration.attach(params[:silhouette_illustration])
        end
      end
    end
  end
end
