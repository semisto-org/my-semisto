module Projects
  # 7b.4-V1.x T1 (ISC-513) — cocher un nœud de la trame Semisto. Le geste est
  # idempotent côté produit : cocher deux fois n'ajoute jamais un doublon (la
  # spine refuse), et un nœud jamais touché n'a simplement pas d'enregistrement.
  #
  # Epic #1014 (ISC-846, Phase 2) — déplacé de
  # `Conceptio::MethodologyItemsController` sous le projet : garde par
  # appartenance au projet (ISC-844).
  class MethodologyItemsController < DesignBaseController
    def create
      return unless ensure_editor!(@design.id)
      node_key = params[:node_key].to_s
      raise ActiveRecord::RecordNotFound unless DesignMethodology.valid_node_key?(node_key)

      # Le geste (créer « fait » ou basculer) vit au modèle, partagé avec l'API.
      MethodologyItem.cocher!(design: @design, node_key: node_key, creator: Current.user)

      redirect_to project_analysis_path(@design, tab: "methodology", step: DesignMethodology.step_for(node_key)),
                  status: :see_other
    end

    def update
      return unless ensure_editor!(@design.id)
      recording = @design.recordings.active.where(recordable_type: "MethodologyItem").find(params[:id])
      recording.recordable.update!(notes: params[:notes].to_s)

      respond_to do |format|
        format.json { head :no_content }
        format.html do
          redirect_to project_analysis_path(@design, tab: "methodology",
                                            step: recording.recordable.step_key), status: :see_other
        end
      end
    end
  end
end
