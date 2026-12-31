# v2 : l'onglet « Tâches » d'une session Academy (`GET /api/v1/my/academy/sessions/:id/tasks`).
# La matière est celle de l'onglet Tâches d'un projet v2 (`ProjectTasks#as_json`),
# précédée de l'en-tête de session et de ce que l'onglet v1 offre en plus :
# « Ajouter une tâche » (pour qui, parmi les membres de la session) et
# « Activer les tâches » quand la session n'a pas encore d'outil.
class AcademySessionTasksResource
  class << self
    def call(page, user:, reading:)
      activity = page.activity
      list = page.list
      tasks = ProjectTasks.new(user, activity).as_json
      offered = Tool.hub_offers?("todoset", activity.hub)
      installed = activity.tools.exists?(kind: "todoset")
      {
        academy_session_tasks: {
          id: list.id,
          header: { session: AcademySessionResource.session(page), tabs: AcademySessionResource.tabs(page, false),
                    settings: "/app/academy/sessions/#{list.id}/settings" },
          can_write: !reading && offered,
          can_enable: !reading && offered && !installed,
          people: reading ? [] : people(activity).map { |u| { id: u.id, name: u.full_name } },
          tool_url: ("/app/projects/#{activity.id}/tasks" if tasks[:todoset]),
          **tasks
        }
      }
    end

    # Les membres humains de la session, par nom : à qui confier une tâche (v1).
    def people(activity) = activity.members.reject(&:ai?).sort_by(&:full_name)
  end
end
