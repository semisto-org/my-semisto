module HubSettings
  # L'écran des OUTILS du hub (#1025). Il était « Renommer les outils » (leur
  # « Rename project tools » d'Adminland) ; il fait désormais les deux gestes que
  # le hub a sur son outillage : NOMMER et ACTIVER/DÉSACTIVER.
  #
  # Le nom choisi vaut pour les PROCHAINS projets : « Changes won't affect
  # existing projects and templates. » Un projet déjà créé garde le sien —
  # renommer une intention n'a pas à réécrire l'histoire.
  #
  # La bascule, elle, vaut TOUT DE SUITE et PARTOUT dans le hub : c'est le
  # réglage par hub des deux constantes de `Tool` (masquage + porte d'entrée).
  # Elle n'efface rien — voir `Hub#disable_tool!`.
  class ToolsController < BaseController
    def index
      @kinds = Tool::KINDS
      # Une seule requête groupée pour les treize lignes : la portée du geste
      # s'annonce avant le clic, elle ne coûte pas treize requêtes.
      @usage = current_hub.projects_using_tool_counts
    end

    def update
      current_hub.rename_tool!(params.require(:kind), params[:name])
      redirect_to hub_settings_tools_path, notice: t("ui.tool_names_saved")
    end

    # Activer / désactiver un type pour CE hub. Le `kind` arrive par l'URL et
    # n'est accepté que s'il est basculable : un `palette` forgé n'écrit rien —
    # le modèle le refuserait de toute façon, mais un 400 vaut mieux qu'un 500.
    def toggle
      kind = params[:kind].to_s
      return head :bad_request unless Tool.togglable_kinds.include?(kind)

      if ActiveModel::Type::Boolean.new.cast(params[:enabled])
        current_hub.enable_tool!(kind)
        message = t("ui.tools_enabled_notice", tool: current_hub.tool_name_for(kind))
      else
        current_hub.disable_tool!(kind)
        message = t("ui.tools_disabled_notice", tool: current_hub.tool_name_for(kind))
      end
      redirect_to hub_settings_tools_path, notice: message
    end
  end
end
