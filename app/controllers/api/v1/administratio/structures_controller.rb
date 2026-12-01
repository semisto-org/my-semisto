module Api
  module V1
    module Administratio
      # Structures juridiques du hub courant. Les ids alimentent structure_id des
      # pièces créées à l'API. Parité interface ↔ API (2026-10-05) : ajouter,
      # modifier (nom, n° d'entreprise, régime TVA, défaut, identité commerciale)
      # et supprimer comme l'écran Administratio › Structures — la suppression
      # reste refusée tant que des pièces y sont rattachées (restrict au modèle).
      class StructuresController < BaseController
        before_action :set_structure, only: %i[update destroy]

        def index
          render json: StructureResource.new(current_hub.structures.ordered).serialize
        end

        def create
          structure = current_hub.structures.create!(structure_params.merge(position: current_hub.structures.count))
          render json: StructureResource.new(structure).serialize, status: :created
        end

        def update
          @structure.update!(structure_params)
          render json: StructureResource.new(@structure).serialize
        end

        def destroy
          if @structure.destroy
            head :no_content
          else
            render_error("undeletable", :unprocessable_content, messages: @structure.errors.full_messages)
          end
        end

        private

        def set_structure
          @structure = current_hub.structures.find(params[:id])
        end

        def structure_params
          params.permit(:name, :enterprise_number, :vat_regime, :default,
                        :address, :email, :phone, :iban, :website, :terms_url, :ubo_confirmed_on,
                        :next_invoice_number, :recommand_company_id)
        end
      end
    end
  end
end
