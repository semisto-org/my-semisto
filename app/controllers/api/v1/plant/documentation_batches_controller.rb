module Api
  module V1
    module Plant
      # ISC-805, ISC-1497/1498 — Nova EN LOT, par l'API. Les trois périmètres
      # des deux écrans de lancement, et eux seuls, décidés par le modèle
      # (`Plant::DocumentationBatch.perimeter`) :
      #   scope_kind=criterion  + field     — les fiches muettes sur ce critère
      #   scope_kind=genus      + genus_id  — les espèces non documentées du genre
      #   scope_kind=selection  + ids[]     — une sélection (25 fiches au plus)
      # Puis `Plant::DocumentationBatch.launch!` : mêmes bornes (200 fiches, pas
      # de relance avant 30 jours), même file.
      #
      # Un périmètre invalide est un 422 `invalid_perimeter` ; un périmètre
      # valable mais sans rien à documenter rend `launched: false`.
      class DocumentationBatchesController < BaseController
        before_action -> { require_scope!(:planto) }

        def create
          kind = params.require(:scope_kind).to_s
          scope, label = ::Plant::DocumentationBatch.perimeter(kind, field: params[:field],
                                                                     genus_id: params[:genus_id], ids: params[:ids])
          return render_error("invalid_perimeter", :unprocessable_content) unless scope

          batch = ::Plant::DocumentationBatch.launch!(scope, kind: kind, label: label, requested_by: Current.user)
          return render json: { launched: false, label: label } unless batch

          render json: { launched: true, batch: { id: batch.id, scope_kind: batch.scope_kind,
                                                  label: batch.scope_label, total: batch.total } },
                 status: :created
        end
      end
    end
  end
end
