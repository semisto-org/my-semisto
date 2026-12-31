module Api
  module V1
    module Administratio
      # Parité interface ↔ API (2026-10-05) — les ASSEMBLÉES GÉNÉRALES du hub
      # (Epic #355, P5), comme l'écran Administratio › AG : créer, modifier,
      # supprimer une AG, et retirer UN de ses documents (l'AG reste). Hub-scopé via
      # `current_hub.general_assemblies` ; la structure porteuse est validée dans le
      # hub par le modèle (`BelongsToStructure`, ISC-204). Les documents arrivent
      # en multipart (`documents[]`) ou par `signed_id` (POST /direct_uploads) et
      # s'AJOUTENT à ceux déjà attachés, comme le formulaire v1 ; le retrait
      # passe par `purge_document`. La liste vit à `GET /my/administration/assemblies`.
      class GeneralAssembliesController < BaseController
        before_action :set_assembly, only: %i[update destroy purge_document]

        def create
          documents = record_documents_param
          assembly = current_hub.general_assemblies.create!(assembly_params)
          assembly.documents.attach(documents) if documents.any?
          render json: { assembly: serialize(assembly) }, status: :created
        end

        def update
          documents = record_documents_param
          @assembly.update!(assembly_params)
          @assembly.documents.attach(documents) if documents.any?
          render json: { assembly: serialize(@assembly) }
        end

        def destroy
          # Priorité 4 — refusée tant que l'AG porte l'approbation de comptes.
          return head :no_content if @assembly.destroy
          render_error("undeletable", :unprocessable_content, messages: @assembly.errors.full_messages)
        end

        # DELETE /administratio/general_assemblies/:id/documents/:document_id — l'id
        # vient de `documents[].id` dans la réponse.
        def purge_document
          @assembly.documents.find(params[:document_id]).purge_later
          render json: { assembly: serialize(@assembly.reload) }
        end

        private

        def set_assembly
          @assembly = current_hub.general_assemblies.find(params[:id])
        end

        def assembly_params
          params.permit(:held_on, :title, :notes, :structure_id)
        end

        def serialize(assembly)
          { id: assembly.id, held_on: assembly.held_on, title: assembly.title, notes: assembly.notes,
            structure_id: assembly.structure_id,
            documents: assembly.documents.map { |d| { id: d.id, filename: d.filename.to_s } } }
        end
      end
    end
  end
end
