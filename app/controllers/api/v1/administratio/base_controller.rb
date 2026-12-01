module Api
  module V1
    module Administratio
      # Surface API dédiée d'Administratio (finances). Les modèles financiers ne
      # sont PAS des recordables (registre ISC-224) : ils ont leur propre namespace,
      # sur le patron de `api/v1/plant/` — mais HUB-SCOPÉ (la garde `set_api_hub`
      # héritée est conservée) et derrière le scope `administratio` (ISC-225).
      class BaseController < Api::V1::BaseController
        before_action -> { require_scope!(:administratio) }

        rescue_from ApiDirectUpload::Refused do |e|
          render_error(e.code, :unprocessable_content)
        end

        private

        # Les justificatifs d'une pièce : `document` (mono — compat) ET
        # `documents[]` (multi — #389) alimentent la MÊME collection. Chacun est
        # soit un fichier multipart, soit le `signed_id` d'un envoi direct
        # (`POST /direct_uploads`, 2026-10-22) — la voie des clients JSON, MCP en tête.
        # Lu AVANT toute écriture : un signed_id refusé ne laisse pas derrière lui
        # une pièce modifiée à moitié.
        def piece_documents_param
          ([ params[:document] ] + Array(params[:documents])).compact_blank.map do |file|
            file.is_a?(String) ? ApiDirectUpload.blob_for!(file, user: Current.user, hub: current_hub) : file
          end
        end
      end
    end
  end
end
