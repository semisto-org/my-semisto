class SubtasksController < ApplicationController
  include TodoLineFrame

  before_action :require_hub

  # 2e relecture #292 : un assigné qui ne voit pas le projet est refusé avant
  # toute écriture (l'écran n'offre que `assignable_users` ; ceci tient le forgé).
  rescue_from TodoComposer::NotProjectMembers do
    redirect_back fallback_location: root_path, alert: t("flash.todos.assignees_not_members")
  end

  # Subtask of a to-do OR a card — both are a child Todo recording (one shared pattern).
  def create
    parent = visible_recording!(%w[Todo Card], params[:todo_id] || params[:card_id])
    # Parité interface ↔ API — la naissance (position, assignés, avis aux
    # abonnés du parent, ISC-133) vit dans `SubtaskComposer`.
    SubtaskComposer.add!(parent, creator: Current.user, title: subtask_params[:title],
                                 due_on: subtask_params[:due_on], assignee_ids: subtask_params[:assignee_ids])
    # LE TIROIR (2026-08-28) — ajoutée depuis le tiroir d'une ligne, la
    # sous-tâche revient par le CADRE de cette ligne : le tiroir se redessine
    # avec elle, sa pastille se recompte, l'écran ne bouge pas. Une redirection
    # aurait rendu le referer — l'URL du DOCUMENT, qui ne porte pas l'état du
    # cadre : le tiroir se serait refermé sous les doigts.
    if todo_line_frame?(parent)
      # …et le curseur revient dans le champ d'ajout : on en écrit rarement une
      # seule. Le cadre entier est remplacé (le contrôleur Stimulus qui le
      # portait ne survit pas), donc le focus est demandé par le SERVEUR, sur la
      # seule ligne qui vient de servir — Turbo honore `autofocus` au rendu d'un
      # stream.
      @composer_focus = parent.id
      return render_todo_line_frame(parent)
    end
    redirect_back fallback_location: root_path
  end

  # La corbeille d'UNE sous-tâche, depuis la liste de son parent (page tâche ou
  # fiche carte). Elle passe par le geste de spine — `trash!`, récupérable —
  # plutôt que par une destruction propre à cet écran : une sous-tâche est un
  # Recording comme un autre, et la corbeille du projet doit la rattraper.
  #
  # La confirmation est portée par l'écran (règle Michael du 2026-08-05).
  def destroy
    parent = visible_recording!(%w[Todo Card], params[:todo_id] || params[:card_id])
    subtask = parent.children.where(recordable_type: "Todo").find(params[:id])
    subtask.trash!
    parent_path = parent.recordable_type == "Card" ? card_path(parent) : todo_path(parent)
    redirect_back fallback_location: parent_path, notice: t("flash.subtasks.trashed")
  end

  # ISC-126 — PATCH .../subtasks/reorder : persiste l'ordre après un glisser.
  # Même forme que `tools#reorder` (#50) : un tableau { id, position } en JSON,
  # appliqué SEULEMENT aux enfants du parent visé (une id forgée pointant
  # ailleurs est ignorée en silence, comme là-bas).
  def reorder
    parent = visible_recording!(%w[Todo Card], params[:todo_id] || params[:card_id])
    SubtaskComposer.reorder!(parent, reorder_params)
    head :no_content
  end

  private

  def subtask_params
    params.require(:todo).permit(:title, :due_on, assignee_ids: [])
  end

  def reorder_params
    params.permit(order: [ :id, :position ]).fetch(:order, []).map(&:to_h)
  end
end
