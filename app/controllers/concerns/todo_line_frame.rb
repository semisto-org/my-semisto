# TF-a — LE CADRE D'UNE LIGNE DE TÂCHE, rejoué.
#
# Trois écrans écrivent la même réponse : cocher une tâche depuis sa ligne
# (`todos#update`), cocher une SOUS-tâche depuis le tiroir de la ligne, et
# ajouter une sous-tâche depuis ce même tiroir (`subtasks#create`). Chacune
# répond par le remplacement du cadre `todo_line_<id>` : la ligne à jour, en
# place, l'écran immobile — leur remote.
#
# Ce qui manquait tant que chaque appelant l'écrivait lui-même : les PASTILLES.
# `_todo_badges` lit `@comment_counts` / `@subtask_counts`, que seuls
# `todosets#show` et `todolists#show` posaient. Une ligne rejouée arrivait donc
# sans ses pastilles — cocher une tâche effaçait « 2/5 » et le nombre de
# commentaires jusqu'au rechargement. Le cadre se rejoue ici, décomptes compris.
module TodoLineFrame
  extend ActiveSupport::Concern

  private

  def todo_line_frame?(recording) = turbo_frame_request_id == "todo_line_#{recording.id}"

  def render_todo_line_frame(line)
    @todoset = line.ancestor_todoset
    @comment_counts = Recording.comment_counts_for([ line.id ])
    @subtask_counts = Recording.subtask_counts_for([ line.id ])
    render turbo_stream: turbo_stream.replace("todo_line_#{line.id}",
      partial: "todosets/todo_line", locals: { todo: line })
  end
end
