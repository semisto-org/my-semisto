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
    include VersEcranReact

    before_action :require_hub
    before_action :set_session

    def show
      vers_ecran_react(@list, "taches")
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
  end
end
