module Api
  module V1
    module Administratio
      # Gouvernance (priorité 4) — le registre des membres d'une structure en PDF,
      # comme le bouton de l'écran Gouvernance.
      class GovernanceController < BaseController
        # GET /administratio/governance/registry[?structure_id=]
        def registre
          structure = current_hub.structures.find_by(id: params[:structure_id]) || Structure.default_for(current_hub)
          pdf = MembersRegisterPdf.new(structure)
          send_data pdf.render, filename: pdf.filename, type: "application/pdf", disposition: "attachment"
        end
      end
    end
  end
end
