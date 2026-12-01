module Api
  module V1
    module HubSettings
      # #1025 — LES OUTILS DU HUB : les NOMMER et les ACTIVER/DÉSACTIVER, comme
      # l'écran `/hub_settings/tools`.
      #
      #   PATCH /hub_settings/tools/{kind}         → `Hub#rename_tool!` (un nom
      #     vide efface la personnalisation ; vaut pour les PROCHAINS projets)
      #   PATCH /hub_settings/tools/{kind}/toggle  → `Hub#enable_tool!` /
      #     `Hub#disable_tool!` (vaut tout de suite, partout ; n'efface rien)
      #
      # Un `kind` inconnu ou non basculable est un 422 NOMMÉ : le modèle lève, le
      # contrôleur traduit — la liste des types acceptés n'est pas recopiée ici.
      class ToolsController < BaseController
        def index
          usage = current_hub.projects_using_tool_counts
          render json: {
            tools: Tool::KINDS.map { |kind|
              { kind: kind, name: current_hub.tool_name_for(kind),
                default_name: current_hub.default_tool_name_for(kind),
                custom_name: current_hub.custom_tool_name?(kind),
                togglable: Tool.togglable_kinds.include?(kind),
                enabled: !current_hub.tool_disabled?(kind),
                projects_count: usage[kind].to_i }
            }
          }
        end

        def update
          kind = params[:kind].to_s
          current_hub.rename_tool!(kind, params[:name])
          render json: { tool: tool_json(kind) }
        rescue ArgumentError
          unknown_tool_kind
        end

        def toggle
          kind = params[:kind].to_s
          if boolean(params.fetch(:enabled))
            current_hub.enable_tool!(kind)
          else
            current_hub.disable_tool!(kind)
          end
          render json: { tool: tool_json(kind) }
        rescue ArgumentError
          unknown_tool_kind
        end

        private

        def tool_json(kind)
          { kind: kind, name: current_hub.tool_name_for(kind), enabled: !current_hub.tool_disabled?(kind) }
        end

        def unknown_tool_kind = render_error("unknown_tool_kind", :unprocessable_content, kind: params[:kind].to_s)
      end
    end
  end
end
