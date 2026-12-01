module Api
  module V1
    module Builder
      # ISC-1154 (#1183) — LA FUSION PAR L'API.
      #
      # Scope `builder` : fusionner est irréversible, c'est un geste de
      # bâtisseur. Les quatre refus viennent du modèle et ressortent sous
      # `cannot_merge` AVEC LEUR RAISON — « la maîtresse est déjà refusée » et
      # « on ne fusionne pas dans soi-même » demandent deux corrections
      # différentes, et un code unique sans raison les confondrait.
      class MergesController < BaseController
        before_action { require_scope!(:builder) }

        rescue_from BuilderRequest::CannotMerge, with: :cannot_merge
        rescue_from BuilderRequest::NotABuilder, with: :not_a_builder

        def create
          recording = demande!(params[:id])
          maitresse = demandes.find_by(id: params[:into])
          return render_error("cannot_merge", :unprocessable_content, reason: "no_master") if maitresse.nil?

          recording.recordable.merge_into!(maitresse.recordable, by: Current.user)
          # DEUX identifiants, parce qu'il y en a deux : `merged_into_id` est
          # celui du RECORDABLE (c'est la colonne, et c'est ce que le serializer
          # rend), `merged_into_recording_id` celui de la page où aller. Ne
          # rendre que l'un des deux obligeait un client à deviner lequel.
          render json: { recording_id: recording.id,
                         merged_into_id: maitresse.recordable_id,
                         merged_into_recording_id: maitresse.id,
                         voters_count: maitresse.recordable.reload.votes_count }
        end

        private

        def cannot_merge(error)
          render_error("cannot_merge", :unprocessable_content, reason: error.message)
        end

        def not_a_builder = render_error("insufficient_scope", :forbidden, required: "builder")
      end
    end
  end
end
