class TodolistsController < ApplicationController
  before_action :require_hub

  # T-k — la page de LISTE (leur permalien `/todolists/<id>`) : le gabarit
  # d'écran, la fraction rendue, les lignes avec leurs gestes, les accomplies
  # visibles sans pli, et le fil de commentaires de la liste (spine).
  def show
    @list = visible_recording!("Todolist", params[:id])
    # La page d'une liste vit dans l'app React (`RedirectionReact`), sauf pour une session Academy, un outil
    # éteint, une liste d'un second outil Tâches (que l'écran React ne lit pas), la prise d'identité et `?ancienne=1`.
    return if redirige_outil_vers_react(@list)

    @todoset = @list.parent
    # #649 — `list_todos` traverse les GROUPES : sans lui, la page de liste
    # ne montrerait que les tâches non groupées.
    todos = @list.list_todos.active.order(:position, :created_at)
    @groups = @list.todo_groups.index_by(&:id)
    @restantes = todos.reject { |t| t.recordable.completed? }
    @accomplies = todos.select { |t| t.recordable.completed? }
    @members = @list.bucket.assignable_users
    @comments = @list.comments.includes(:recordable, :creator)
    # Les mêmes décomptes groupés que l'écran To-dos (T-i/T-j) — zéro N+1.
    ids = todos.map(&:id)
    @comment_counts = Recording.comment_counts_for(ids)
    @subtask_counts = Recording.subtask_counts_for(ids)
  end

  def create
    todoset = visible_recording!("Todoset", params[:todoset_id])
    p = params.require(:todolist).permit(:title, :description, :track_on_hill)
    # `has_rich_text :description` — leur formulaire de nouvelle liste porte ce
    # champ, et « Track this list on the Hill Chart » dès la création. Le geste
    # vit au modèle (`Todolist.add_to!`), que l'API appelle aussi.
    Todolist.add_to!(todoset, creator: Current.user, title: p[:title], description: p[:description],
                              track_on_hill: p[:track_on_hill] == "1")
    redirect_to todoset_return_path(todoset), notice: t("flash.todolists.created")
  end

  # Renommer une liste et changer sa description.
  def rename
    list = visible_recording!("Todolist", params[:id])
    list.recordable.rename!(params.require(:todolist).permit(:title, :description))
    # Renommée depuis SA page (`?retour=todolist`), on y reste.
    retour = params[:retour] == "todolist" ? todolist_path(list) : todoset_return_path(list.parent)
    redirect_to retour, notice: t("flash.todolists.updated")
  end

  def update
    list = visible_recording!("Todolist", params[:id])
    list.recordable.update!(hill_position: params.require(:todolist).permit(:hill_position)[:hill_position])
    redirect_to todoset_return_path(list.parent)
  end

  # ISC-136 — ••• → "Track this on the Hill Chart". Assigns a stable dot colour
  # (cycled across the todoset) and a starting position on first track.
  def track_on_hill
    list = visible_recording!("Todolist", params[:id])
    list.recordable.track_on_hill!(list.parent)
    redirect_to retour_du_suivi(list)
  end

  def untrack_on_hill
    list = visible_recording!("Todolist", params[:id])
    list.recordable.untrack_on_hill!
    redirect_to retour_du_suivi(list)
  end

  # #738 — le drag & drop des LISTES d'un todoset. Même forme que
  # `todos#reorder` (ISC-613) : le client PATCHe l'ordre COMPLET du todoset,
  # relu du DOM vivant — jamais deviné ici. Pas d'ADOPTION en revanche : une
  # liste ne change pas de todoset au glisser (ça, c'est « Déplacer », #647),
  # et la portée de la requête EST le refus d'un id étranger.
  def reorder
    todoset = visible_recording!("Todoset", params[:todoset_id])
    Todolist.reorder_in!(todoset, reorder_params, scope: visible_recordings)
    head :no_content
  end

  private

  # ISC-889 — le suivi se décide à DEUX endroits : au menu d'une liste, et sur
  # l'écran « Paramètres du hill chart ». Le geste est le même ; seul l'écran de
  # retour change, et il le dit lui-même plutôt que d'être deviné ici.
  def retour_du_suivi(list)
    params[:retour] == "reglages" ? hill_chart_settings_path(list.parent) : todoset_return_path(list.parent)
  end

  def reorder_params
    params.permit(order: [ :id, :position ]).fetch(:order, []).map(&:to_h)
  end
end
