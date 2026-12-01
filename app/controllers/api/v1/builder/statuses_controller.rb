module Api
  module V1
    module Builder
      # ISC-1163 (#1184) — LE STATUT PAR L'API : PARITÉ DE GESTE.
      #
      # `transition!` est la MÊME méthode que l'écran appelle. Les trois refus
      # sortent donc du même endroit, avec la même règle — et un agent qui
      # tenterait `new → delivered` reçoit exactement ce qu'un bâtisseur verrait
      # en flash.
      #
      # 422 et non 400 pour `transition_not_allowed` : la requête est bien
      # formée, c'est l'ÉTAT de la ressource qui la refuse. Et elle porte
      # `from`/`to`, parce qu'un agent qui sait d'où il part sait quoi demander
      # ensuite.
      class StatusesController < BaseController
        before_action { require_scope!(:builder) }

        rescue_from BuilderRequest::TransitionNotAllowed, with: :transition_not_allowed
        rescue_from BuilderRequest::ReasonRequired, with: :reason_required
        rescue_from BuilderRequest::NotABuilder, with: :not_a_builder

        def update
          recording = demande!(params[:id])
          recording.recordable.transition!(to: params[:status], by: Current.user,
                                           note: params[:note].presence,
                                           reason: params[:reason].presence)
          render json: { recording: RecordingResource.new(recording.reload).serializable_hash }
        end

        private

        def transition_not_allowed(error)
          depuis, vers = error.message.to_s.split("→")
          render_error("transition_not_allowed", :unprocessable_content, from: depuis, to: vers)
        end

        def reason_required
          render_error("reason_required", :unprocessable_content,
                       minimum: BuilderRequest::DECLINED_REASON_MIN)
        end

        def not_a_builder = render_error("insufficient_scope", :forbidden, required: "builder")
      end
    end
  end
end
