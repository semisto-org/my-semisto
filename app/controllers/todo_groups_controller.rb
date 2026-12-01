# #649 — les GROUPES de tâches (leur « Add a group », VISUAL-SPEC §20).
#
# Le contrôleur est mince à dessein : un groupe naît dans sa liste, se renomme,
# et c'est tout. Son archivage, sa corbeille, ses commentaires, sa recherche et
# son API viennent de la spine (`Recording`) — c'est exactement ce qu'on achetait
# en faisant du groupe une ENTITÉ plutôt qu'une chaîne.
class TodoGroupsController < ApplicationController
  before_action :require_hub

  def create
    list = visible_recording!("Todolist", params[:todolist_id])
    # Parité interface ↔ API — la naissance (au pied des groupes, trace) vit au
    # modèle (`TodoGroup.add_to!`).
    TodoGroup.add_to!(list, creator: Current.user, title: params.dig(:todo_group, :title))
    redirect_to todoset_return_path(list.ancestor_todoset, q: params[:q].presence,
                  display: params[:display].presence, completed: params[:completed].presence),
                notice: t("flash.todo_groups.added")
  end

  def update
    groupe = visible_recording!("TodoGroup", params[:id])
    groupe.recordable.rename!(params.require(:todo_group)[:title])
    redirect_to todoset_return_path(groupe.ancestor_todoset, q: params[:q].presence,
                  display: params[:display].presence, completed: params[:completed].presence),
                notice: t("flash.todo_groups.renamed")
  end

  # #738 — le drag & drop des GROUPES, DANS leur liste. Même forme que
  # `todos#reorder` (ISC-613) et `todolists#reorder` : le client PATCHe l'ordre
  # COMPLET du conteneur, relu du DOM vivant — jamais deviné ici. Sans
  # l'ADOPTION de son aîné, en revanche : un groupe ne change pas de liste par
  # ce geste (#738, périmètre). Un id qui n'est pas un groupe de CETTE liste
  # n'est pas trouvé — la portée de la requête EST le refus.
  def reorder
    list = visible_recording!("Todolist", params[:todolist_id])
    TodoGroup.reorder_in!(list, reorder_params, scope: visible_recordings)
    head :no_content
  end

  private

  def reorder_params
    params.permit(order: [ :id, :position ]).fetch(:order, []).map(&:to_h)
  end
end
