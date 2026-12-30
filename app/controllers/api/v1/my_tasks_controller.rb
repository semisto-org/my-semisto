module Api
  module V1
    # v2 : « Mes tâches » pour l'app web, tous hubs fusionnés (`MesTaches`).
    # Les GESTES (cocher, « ma journée », rappels) restent ceux de la spine :
    # PATCH /recordings/:id, POST|DELETE /recordings/:id/up_next,
    # PATCH /my/reminders/:id, avec le hub de la ligne en X-Hub-Id.
    #
    # Ceux de la v1 `MyTasksController` ont ici leur porte, avec les MÊMES
    # modèles : la création rapide (`QuickTask`, une to-do dans un projet, un
    # point pour une réunion à venir, un rappel à soi) et le déplacement d'une
    # to-do (`TaskMove`). Archiver passe par POST /recordings/:id/archive, ranger
    # un rappel par POST /my/reminders/:id/move. Chaque geste se joue dans le hub
    # de X-Hub-Id, comme l'écran v1 dans le hub courant.
    class MyTasksController < BaseController
      before_action -> { require_scope!(:projecto) }, only: %i[create move]

      def index
        render json: { my_tasks: MesTaches.new(Current.user).ouvertes.merge(date: Date.current.iso8601, hubs: hubs) }
      end

      def completed
        render json: { my_tasks: MesTaches.new(Current.user).terminees.merge(hubs: hubs) }
      end

      def delegated
        taches = MesTaches.new(Current.user)
        render json: { my_tasks: { groupes: taches.confiees, terminees: taches.confiees_terminees, date: Date.current.iso8601, hubs: hubs } }
      end

      # Ce que la création rapide et « Déplacer » proposent, hub par hub : les
      # projets où une to-do peut naître (`QuickTask#projects`), les réunions à
      # venir où je peux poser ou proposer un point, et les listes où ranger
      # (`TaskMove#destinations`, « Tâches libres » d'abord).
      def choices
        render json: { my_task_choices: { hubs: MesTaches.new(Current.user).hubs.map { |hub| choix_du_hub(hub) } } }
      end

      # La création rapide de la v1, dans le hub de X-Hub-Id. 201 et ce que
      # l'écran dit après coup ; 422 `invalid` avec les phrases du modèle.
      def create
        quick = QuickTask.new(user: Current.user, hub: Current.hub, **quick_params)
        return render_error("invalid", :unprocessable_content, messages: quick.errors.full_messages) unless quick.save

        render json: { my_task: compte_rendu(quick) }, status: :created
      end

      # Déplacer une to-do de « Mes tâches » (`TaskMove#move_todo!`). La
      # destination est l'une de celles que `choices` propose ; toute autre est
      # refusée (`move_refused`), comme en v1.
      def move
        recording = Recording.visible_to(Current.user, Current.hub).active.find(params[:id])
        liste = TaskMove.new(user: Current.user, hub: Current.hub).move_todo!(recording, params.require(:destination).to_s)
        render json: { my_task: { id: recording.id, place: TaskMove.label_for(liste),
                                  message: I18n.t("my_tasks.move.done", place: TaskMove.label_for(liste)) } }
      rescue TaskMove::Refused, Project::ReadOnlyAccess
        render_error("move_refused", :unprocessable_content, message: I18n.t("my_tasks.move.refused"))
      end

      private

      def hubs = MesTaches.new(Current.user).hubs.map { |h| { id: h.id, name: h.name } }

      def quick_params
        params.permit(:title, :destination, :due_on, :project_id, :schedule_entry_id).to_h.symbolize_keys
      end

      def choix_du_hub(hub)
        quick = QuickTask.new(user: Current.user, hub: hub)
        {
          id: hub.id, name: hub.name,
          projects: quick.projects.map { |p| { id: p.id, name: p.name } },
          meetings: quick.meetings.map { |e|
            { id: e.id, title: e.recording.title, date: e.starts_at.to_date.iso8601, organizes: quick.organizes?(e) }
          },
          destinations: TaskMove.new(user: Current.user, hub: hub).destinations.map { |(projet, entrees)|
            { project: projet, entries: entrees.map { |(libelle, valeur)| { value: valeur, label: libelle } } }
          }
        }
      end

      # Ce que la v1 dit après une création (`MyTasksController#compte_rendu`),
      # avec l'adresse v2 de ce qui est né quand il en a une.
      def compte_rendu(quick)
        case quick.destination
        when "project"
          { destination: "project", message: I18n.t("my_tasks.quick.done_project", project: quick.project.name),
            id: quick.result.id, url: "/app/projects/#{quick.project.id}/todos/#{quick.result.id}" }
        when "meeting"
          entree = quick.meeting
          cle = quick.result.is_a?(AgendaItem) ? "done_agenda_item" : "done_proposal"
          { destination: "meeting",
            message: I18n.t("my_tasks.quick.#{cle}", meeting: entree.recording.title, date: I18n.l(entree.starts_at.to_date, format: "%-d %b")),
            url: "/app/meetings/#{entree.recording.id}" }
        else
          { destination: "reminder", message: I18n.t("my_tasks.quick.done_reminder"), id: quick.result.id }
        end
      end
    end
  end
end
