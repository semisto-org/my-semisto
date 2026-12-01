module Api
  module V1
    module Projects
      # Parité interface ↔ API — ÉDITER UN DEVIS EN BROUILLON et ses LIGNES.
      #
      # Jumeau de `Projects::QuotesController#update` (les termes : validité,
      # commentaire au client, TVA, titre) et de `Projects::QuoteLinesController#update`
      # (désignation, quantité, unité, prix). Les écritures passent par le modèle
      # (`Quote#update_terms!`, `QuoteLine#reviser!`) ; le verrou d'un devis figé
      # (`Quote#editable?`) est dit ici en 422 `quote_locked` — la ligne, elle, le
      # rencontre dans sa validation. Le cycle de vie (envoyer, accepter, nouvelle
      # version) a ses gestes à la spine (`/recordings/{id}/quote_*`), la création
      # et la corbeille aussi.
      class QuotesController < DesignBaseController
        def update
          return unless ensure_editor!

          recording = @design.recordings.active.where(recordable_type: "Quote").find(params[:id])
          quote = recording.recordable
          return render_error("quote_locked", :unprocessable_content) unless quote.editable?

          recording.update!(title: params[:title]) if params[:title].present?
          quote.update_terms!(params.permit(:valid_until, :client_comment, :vat_rate), hub: @design.hub)
          render json: RecordingResource.new(recording.reload).serialize
        end

        def update_line
          return unless ensure_editor!

          recording = @design.recordings.active.where(recordable_type: "QuoteLine").find(params[:id])
          line = recording.recordable
          line.reviser!(params.permit(:description, :quantity, :unit, :unit_price))
          # Les totaux voyagent avec la ligne, comme dans la réponse de l'autosave
          # de l'écran : ils se CALCULENT au modèle, jamais chez le client.
          quote = line.quote
          payload = JSON.parse(RecordingResource.new(recording.reload).serialize)
          render json: payload.merge("totals" => { "subtotal_cents" => quote&.subtotal_cents,
                                                   "vat_cents" => quote&.vat_cents,
                                                   "total_cents" => quote&.total_cents })
        rescue ActiveRecord::RecordInvalid => e
          raise unless e.record.errors.of_kind?(:base, :quote_locked)

          render_error("quote_locked", :unprocessable_content)
        end
      end
    end
  end
end
