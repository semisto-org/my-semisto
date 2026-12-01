module Api
  module V1
    module Projects
      # #1159 — METTRE EN VEILLE ET RÉVEILLER, PAR L'API.
      #
      # Jumeau de `Projects::DesignHoldsController`. La veille est un drapeau à
      # côté de la phase — ce contrôleur n'écrit que deux colonnes, par les
      # méthodes du modèle (`put_design_on_hold!` / `wake_design!`), jamais par
      # un `update` d'attributs nus : la borne « seul un design se met en veille »
      # vit au MODÈLE, et l'API ne la contourne pas.
      #
      # GARDE — `ensure_coordination_editor!`, comme à l'écran : la veille est un
      # geste de réunion, posé depuis une liste où l'on n'est membre de rien.
      class DesignHoldsController < DesignBaseController
        def create
          return unless ensure_coordination_editor!

          @design.put_design_on_hold!(reason: params[:reason].presence,
                                      since: params[:since].presence || Date.current)
          render_design
        end

        def destroy
          return unless ensure_coordination_editor!

          @design.wake_design!
          render_design
        end
      end
    end
  end
end
