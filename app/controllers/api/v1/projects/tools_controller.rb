module Api
  module V1
    module Projects
      # L'outillage d'un projet ne se posait qu'à sa création (`POST /projects`,
      # paramètre `tools[]`). Après coup, plus rien : un projet né d'un import —
      # ou d'un outil qu'on quitte — restait sans To-dos et sans Tableau de
      # messages, et rien de ce qu'on voulait y déposer n'avait de conteneur.
      # C'était un geste d'écran, donc pas un geste d'agent.
      #
      # Parité interface ↔ API (2026-10-05) — et le reste du dock aussi :
      # régler une instance (`update` : allumer/éteindre, renommer, URL d'un lien
      # externe, description, réglages — `Tool#update_instance`), la retirer
      # (`destroy`, seulement si `Tool#removable?` : un lien externe, ou un
      # outil vide) et réagencer le dock (`reorder`, `Project#apply_tools_layout!`).
      # La garde est celle de l'écran : installer, régler et retirer un outil
      # sont des réglages du projet (C0 : `Project#manageable_by?`, admins du
      # projet et du hub) ; réagencer le dock reste à tout membre du projet.
      class ToolsController < BaseController
        before_action -> { require_scope!(:projecto) }

        def create
          project = accessible_projects.find(params[:project_id])
          return render_error("project_admins_only", :forbidden) unless project.manageable_by?(Current.user)

          # #1025 — la liste installable est celle DE CE HUB : elle retire en plus
          # ce que l'écran des outils a éteint. Même refus, même code d'erreur —
          # un client n'a pas à distinguer « jamais installable » de « éteint
          # ici », il a juste à savoir que la porte est fermée.
          kind = params[:kind].to_s
          installables = Tool.installable_kinds_for(Current.hub)
          unless installables.include?(kind)
            return render_error("tool_not_installable", :unprocessable_content,
                                kind: kind, installable: installables)
          end
          # Un lien externe (ou une carte du Designer) sans URL est une tuile qui
          # ne mène nulle part. Le
          # modèle le refuse déjà ; le dire ici évite un 422 générique.
          if Tool::URL_KINDS.include?(kind) && params[:url].blank?
            return render_error("url_required", :unprocessable_content, kind: kind)
          end

          # Idempotence. Un agent qui répare un projet ne doit pas avoir à savoir
          # s'il l'a déjà réparé : réinstaller rend l'outil existant sous 200, au
          # lieu d'en empiler un second du même genre. Les liens externes et les
          # cartes du Designer font exception — en avoir plusieurs est normal.
          if Tool::URL_KINDS.exclude?(kind) && (existing = project.tools.find_by(kind: kind))
            return render json: ToolResource.new(existing).serialize, status: :ok
          end

          tool = project.install_tool!(kind: kind, creator: Current.user,
                                       name: params[:name].presence, url: params[:url].presence)
          render json: ToolResource.new(tool).serialize, status: :created
        end

        def update
          project, tool = project_and_tool
          return if performed?

          attrs = params.permit(:enabled, :name, :url, :description)
          unless tool.update_instance(attrs, settings: params[:settings])
            return render_invalid(ActiveRecord::RecordInvalid.new(tool))
          end

          render json: ToolResource.new(project.tools.find(tool.id)).serialize
        end

        def destroy
          _project, tool = project_and_tool
          return if performed?
          return render_error("tool_not_empty", :unprocessable_content, kind: tool.kind) unless tool.removable?

          tool.destroy!
          head :no_content
        end

        # Corps : `order: [{ id:, column:, position: }, …]` — la forme du
        # glisser-déposer de l'écran. Un id d'un autre projet est ignoré (le
        # modèle ne réagence que les outils DE CE projet).
        def reorder
          project = accessible_projects.find(params[:project_id])
          return render_error("forbidden", :forbidden) unless member_or_admin?(project)

          order = params.permit(order: %i[id column position]).fetch(:order, []).map(&:to_h)
          project.apply_tools_layout!(order)
          head :no_content
        end

        private

        def project_and_tool
          project = accessible_projects.find(params[:project_id])
          return render_error("project_admins_only", :forbidden) unless project.manageable_by?(Current.user)

          [ project, project.tools.find(params[:id]) ]
        end

        # La même règle qu'à l'écran (`ToolsController#project_member?`) : membre
        # du projet, ou admin du hub.
        def member_or_admin?(project)
          project.members.include?(Current.user) ||
            Membership.exists?(user_id: Current.user&.id, hub_id: Current.hub.id, role: "admin")
        end
      end
    end
  end
end
