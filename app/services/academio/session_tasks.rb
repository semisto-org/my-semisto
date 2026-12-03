module Academio
  # LES TÂCHES D'UNE SESSION (refonte, étape 6 — 2026-10-16 ; note « Academy, QG
  # de la coordination », étape 4 : « des vraies to-dos par session »).
  #
  # De VRAIES to-dos, dans l'outil To-dos de la session. Les modèles de tâches
  # du type d'activité (`task_templates`) ont été retirés le 2026-10-28 : les
  # tâches prévues d'une session viennent désormais de son workflow
  # (Academio::WorkflowRunner, qui passe par `todoset!`).
  class SessionTasks
    def self.todoset(project) = project.tools.find_by(kind: "todoset")&.root_recording

    # Sous le verrou de l'activité : deux « Activer » (ou deux ajouts) simultanés
    # sur une session sans outil n'en installent qu'un, le second relit le premier.
    def self.todoset!(project, creator:)
      todoset(project) || project.with_lock { todoset(project) || project.install_tool!(kind: "todoset", creator: creator).root_recording }
    end

    # Les listes de la session (la liste système des tâches libres comprise,
    # puisque c'est là que tombe une tâche ajoutée sans liste), dans l'ordre.
    def self.lists(project)
      root = todoset(project)
      return [] unless root

      root.children.active.where(recordable_type: "Todolist").order(:position, :id).includes(:recordable).to_a
    end
  end
end
