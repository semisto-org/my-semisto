module Api
  module V1
    module Projects
      # #1159 — CLASSER SANS SUITE ET REPRENDRE, PAR L'API.
      #
      # Jumeau de `Projects::DesignOutcomesController`. Ce que ça referme :
      # `PATCH /projects/{id}` avec `status=archived` sortait le projet des
      # en-cours SANS poser `design_outcome` — il disparaissait des listes sans
      # apparaître dans « Classées sans suite ». Une perte d'information
      # silencieuse ; c'est ce geste-ci qui écrit le motif, la note et la date
      # AVANT d'archiver, en une transaction (`Project#drop_design!`).
      #
      # Les deux bornes du geste (seul un design, et seulement depuis une phase
      # de DEMANDE) vivent au MODÈLE : 422 `not_a_request` ici, alerte à l'écran
      # là-bas, une seule règle.
      class DesignOutcomesController < DesignBaseController
        def create
          return unless ensure_coordination_editor!

          @design.drop_design!(outcome: params.require(:outcome),
                               note: params[:note].presence,
                               on: params[:on].presence || Date.current)
          render_design
        rescue Project::DesignNotARequest => e
          render_error("not_a_request", :unprocessable_content, message: e.message)
        end

        def destroy
          return unless ensure_coordination_editor!

          @design.resume_design!
          render_design
        end

        private

        # « Reprendre » agit sur un projet ARCHIVÉ : la porte de lecture par
        # défaut (`design_coordination_for`, bornée `active`) ne le voit pas.
        # Même porte, autre statut — jamais un scope plus large. C'est
        # exactement l'override de l'écran.
        def design_scope
          return super unless action_name == "destroy"

          Project.design_dropped_for(Current.user, Current.hub)
        end
      end
    end
  end
end
