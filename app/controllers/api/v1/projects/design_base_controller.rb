module Api
  module V1
    module Projects
      # #1159 — SOCLE DES GESTES DU TRIAGE DESIGN PAR L'API.
      #
      # « L'API doit pouvoir tout faire comme un utilisateur dans l'UI »
      # (Michael, 2026-09-08). Les gestes du triage — passage de phase, veille,
      # classement sans suite, porteurs — existaient comme contrôleurs Projecto
      # et n'avaient aucune porte API : mettre à jour la page « Demandes »
      # depuis Slack demandait un navigateur.
      #
      # Ce socle est le JUMEAU API de `Projects::DesignBaseController`, et il
      # ne redit rien de ce que celui-ci dit :
      #   - la porte est le MÊME scope (`Project.design_coordination_for`) →
      #     404 sur un projet d'un autre hub, sur un non-design, sur la
      #     corbeille, et sur un chantier qu'on ne coordonne pas ;
      #   - les gardes d'écriture sont la MÊME règle (`ConceptionWriteAccess`),
      #     extraite en #1159 précisément pour ne pas la recopier ici.
      #
      # La seule différence est le RENDU du refus : 403 + code machine (`read_only`,
      # `coordination_read_only`) au lieu d'un 303 avec une alerte en français.
      # Le rôle Lecteur de session, lui, n'existe pas ici : un jeton n'a pas de
      # session, donc `session_reader:` reste false — un porteur de jeton membre
      # du projet écrit toujours.
      class DesignBaseController < BaseController
        before_action -> { require_scope!(:projecto) }
        before_action :set_design

        private

        def set_design
          return if performed?

          @design = design_scope.find(params[:project_id])
        end

        # Les bornes (hub, `kind: design`, `active`, hors gabarit) sont tenues au
        # MODÈLE : une garde écrite ici se contournerait par l'API polymorphe.
        def design_scope = Project.design_coordination_for(Current.user, Current.hub)

        def access
          @access ||= ConceptionWriteAccess.new(user: Current.user, hub: Current.hub, design_id: @design.id)
        end

        # Une écriture ordinaire du chantier (les porteurs, la surface).
        def ensure_editor! = refuse_or_true(access.write_refusal)

        # Un geste de coordination (phase, veille, classement, prochaine étape).
        def ensure_coordination_editor! = refuse_or_true(access.coordination_refusal)

        def refuse_or_true(refusal)
          return true unless refusal

          render_error(refusal.to_s, :forbidden)
          false
        end

        # Tout geste rend LE PROJET : un agent qui vient de classer une demande
        # veut lire l'état complet qui en résulte, pas un accusé de réception.
        def render_design(status: :ok)
          render json: ProjectResource.new(@design.reload).serialize, status: status
        end
      end
    end
  end
end
