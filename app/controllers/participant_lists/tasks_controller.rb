module ParticipantLists
  # L'ONGLET « TÂCHES » D'UNE SESSION (refonte, étape 6 — 2026-10-16 ; note
  # « Academy, QG de la coordination », étape 4).
  #
  # Les vraies to-dos de la session, rassemblées sans quitter la session : on
  # les lit par liste, on les coche, on en ajoute. Ce sont les to-dos de l'outil
  # To-dos du projet, rien d'autre — elles vivent donc aussi dans « Mes tâches »
  # de qui les porte, et leur page reste celle de l'outil.
  #
  # Les écritures passent par les portes qui existent : cocher par
  # `TodosController#update`, ajouter par `TodosController#create`
  # (`retour=session` ramène ici). Le seul geste propre à l'onglet est `seed` :
  # installer l'outil To-dos sur une session qui n'en a pas.
  #
  # Porte Projecto, gardée par la visibilité du recording — aucun grant.
  class TasksController < ApplicationController
    before_action :require_hub
    before_action :set_session

    def show
      @header = Academio::SessionHeader.new(@list)
      @root = Academio::SessionTasks.todoset(@activity)
      @lists = Academio::SessionTasks.lists(@activity)
      @todos_by_list = todos_by_list(@lists)
      @lecture = lecture_seule?(@list)
      @people = @activity.members.reject(&:ai?).sort_by(&:full_name) unless @lecture
    end

    # « Activer les tâches » : installe l'outil To-dos sur une session qui n'en a pas.
    def seed
      return head :forbidden if lecture_seule?(@list)

      Academio::SessionTasks.todoset!(@activity, creator: Current.user)
      redirect_to participant_list_tasks_path(@list)
    end

    private

    def set_session
      @list = visible_recording!("ParticipantList", params[:participant_list_id])
      @activity = @list.bucket
      raise ActiveRecord::RecordNotFound unless @activity.academy?
    end

    # Les tâches de premier rang de chaque liste — posées dans la liste ou dans
    # l'un de ses groupes. Les sous-tâches se lisent sur la page de leur tâche.
    def todos_by_list(lists)
      return {} if lists.empty?

      list_ids = lists.map(&:id)
      groups = Recording.active.where(parent_id: list_ids, recordable_type: "TodoGroup").pluck(:id, :parent_id).to_h
      container_to_list = list_ids.index_with(&:itself).merge(groups)
      todos = Recording.active.where(bucket_id: @activity.id, recordable_type: "Todo", parent_id: container_to_list.keys)
                       .includes(recordable: :assignees).order(:position, :id).to_a
      todos.group_by { |rec| container_to_list[rec.parent_id] }
    end
  end
end
