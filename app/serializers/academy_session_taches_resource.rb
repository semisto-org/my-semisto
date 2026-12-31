# v2 : l'onglet « Tâches » d'une session Academy (`GET /api/v1/my/academy/sessions/:id/tasks`).
# La matière est celle de l'onglet Tâches d'un projet v2 (`TachesDuProjet#as_json`),
# précédée de l'en-tête de session et de ce que l'onglet v1 offre en plus :
# « Ajouter une tâche » (pour qui, parmi les membres de la session) et
# « Activer les tâches » quand la session n'a pas encore d'outil.
class AcademySessionTachesResource
  class << self
    def call(page, user:, lecture:)
      activity = page.activity
      list = page.list
      tasks = TachesDuProjet.new(user, activity).as_json
      offered = Tool.hub_offers?("todoset", activity.hub)
      installed = activity.tools.exists?(kind: "todoset")
      {
        academy_session_tasks: {
          id: list.id,
          entete: { session: AcademySessionResource.session(page), onglets: AcademySessionResource.onglets(page, false),
                    reglages: "/app/academy/sessions/#{list.id}/settings" },
          can_write: !lecture && offered,
          can_enable: !lecture && offered && !installed,
          personnes: lecture ? [] : personnes(activity).map { |u| { id: u.id, nom: u.full_name } },
          outil_url: ("/app/projects/#{activity.id}/tasks" if tasks[:todoset]),
          **tasks
        }
      }
    end

    # Les membres humains de la session, par nom : à qui confier une tâche (v1).
    def personnes(activity) = activity.members.reject(&:ai?).sort_by(&:full_name)
  end
end
