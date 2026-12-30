module Api
  module V1
    # v2 : l'onglet « Tâches » de l'Academy (`/app/academy/tasks`), jumeau de
    # `::Academio::TasksController`. Les to-dos du projet du pôle Academy puis
    # des sessions actives, projet par projet ; les filtres « Toutes / Les
    # miennes » et une session.
    #
    # Aucune règle d'accès n'est réécrite : la garde est la lentille `academio`
    # (`Academio::BaseController`), les projets partent d'`accessible_projects`
    # comme en v1, et chaque projet se lit par `TachesDuProjet`, la matière de
    # l'onglet Tâches d'un projet v2 (lecture seule, ordre des listes, tâches
    # libres). Cocher et ajouter dans une liste passent par les portes
    # existantes (PATCH /recordings/:id, POST /todolists/:id/todos), avec le hub
    # du projet en X-Hub-Id.
    class MyAcademyTasksController < Academio::BaseController
      def index
        projects = projets_de_la_lentille
        chosen = projects.find { |p| p.id == params[:session_id].to_i } if params[:session_id].present?
        mine = params[:filter] == "mine"
        blocks = (chosen ? [ chosen ] : projects).filter_map { |p| bloc(p, choisi: chosen, miennes: mine) }
        render json: AcademyTachesResource.new(
          { projets: projects, choisi: chosen, miennes: mine, blocs: blocks, personnes: personnes }
        ).serialize
      end

      # « Ajouter une tâche » : la tâche tombe dans les tâches libres du projet
      # choisi, par `TodoComposer.add!`, comme en v1. Une session sans outil
      # Tâches le reçoit ici (`SessionTasks.todoset!`).
      def create
        project = projets_de_la_lentille.find { |p| p.id == params[:project_id].to_i } or return render_not_found
        return render_error("read_only_project", :forbidden) unless project.writable_by?(Current.user)

        root = ::Academio::SessionTasks.todoset!(project, creator: Current.user)
        list = root.loose_todolist!(creator: Current.user)
        task = TodoComposer.add!(list, creator: Current.user, attrs: attributs_de_la_tache, borner: false)
        render json: { tache: { id: task.id, title: task.title, project_id: project.id } }, status: :created
      end

      # « Nouvelle liste » : comme `academio/tasks#create_list` en v1. Une session
      # sans outil Tâches le reçoit ici (`SessionTasks.todoset!`, qui crée l'outil
      # et la liste en un geste) ; la liste naît par `Todolist.add_to!`, la même
      # porte que l'écran To-dos et l'API. Le projet est l'un de ceux de l'onglet
      # (jamais un id libre) : sinon 404 ; sans droit d'écriture, 403.
      def create_list
        project = projets_de_la_lentille.find { |p| p.id == params[:project_id].to_i } or return render_not_found
        return render_error("read_only_project", :forbidden) unless project.writable_by?(Current.user)
        return render_error("title_required", :unprocessable_content, field: "title") if params[:title].to_s.squish.empty?

        description = params[:description].presence
        description = CorpsRicheAvecPieces.resoudre(description.to_s, user: Current.user, hub: Current.hub) if description
        todoset = ::Academio::SessionTasks.todoset!(project, creator: Current.user)
        list = Todolist.add_to!(todoset, creator: Current.user, title: params[:title].to_s.strip, description: description,
                                          track_on_hill: ActiveModel::Type::Boolean.new.cast(params[:track_on_hill]) || false)
        render json: { liste: { id: list.id, title: list.title, project_id: project.id, todoset_id: todoset.id } }, status: :created
      rescue ApiDirectUpload::Refused => e
        render_error(e.code, :unprocessable_content, field: "description")
      end

      private

      # Comme la v1 : le projet du pôle Academy d'abord, puis les sessions
      # actives, de la plus proche à la plus lointaine.
      def projets_de_la_lentille
        @projets_de_la_lentille ||= begin
          house = Current.hub.poles.find_by(canonical_key: "academy")&.projet_maison
          sessions = hub_academy_projects.includes(:training_type).to_a
          Project.preload_academy_session_bounds(sessions)
          sessions = sessions.sort_by { |s| [ s.academy_first_day || Date.new(9999), s.name ] }
          [ (accessible_projects.find_by(id: house.id) if house), *sessions ].compact.uniq
        end
      end

      # [projet, tâches] ou nil. Sans session choisie, un projet sans rien à faire
      # (aucune liste, ou aucune tâche à soi sous « Les miennes ») ne prend pas de
      # place ; la session choisie se montre toujours, outil absent compris.
      def bloc(project, choisi:, miennes:)
        tasks = TachesDuProjet.new(Current.user, project, gestes: false).as_json
        todoset = tasks[:todoset]
        return (choisi ? [ project, tasks ] : nil) unless todoset

        todoset = a_moi(todoset) if miennes
        tasks = tasks.merge(todoset: todoset)
        return [ project, tasks ] if choisi
        return nil if vide?(todoset)

        [ project, tasks ]
      end

      def vide?(todoset)
        todoset[:listes].empty? && todoset[:libres][:taches].empty? && todoset[:libres][:terminees].empty?
      end

      # « Les miennes » (v1 `only_ids`) : les tâches assignées à la personne ; une
      # liste sans tâche retenue disparaît.
      def a_moi(todoset)
        mine = ->(t) { t[:assignees].any? { |a| a[:id] == Current.user.id } }
        keep = ->(ts) { ts.select(&mine) }
        lists = todoset[:listes].filter_map do |l|
          groups = l[:groupes].map { |g| g.merge(taches: keep.call(g[:taches])) }.reject { |g| g[:taches].empty? }
          list = l.merge(taches: keep.call(l[:taches]), groupes: groups, terminees: keep.call(l[:terminees]))
          list unless list[:taches].empty? && groups.empty? && list[:terminees].empty?
        end
        free = todoset[:libres].merge(taches: keep.call(todoset[:libres][:taches]),
                                        terminees: keep.call(todoset[:libres][:terminees]))
        todoset.merge(listes: lists, libres: free)
      end

      # Les personnes à qui confier une tâche : les humains du hub, comme la v1.
      def personnes
        Current.hub.users.where(kind: "human").order(:first_name, :last_name).to_a
      end

      def attributs_de_la_tache
        p = params.permit(:title, :due_on, assignee_ids: [])
        ids = Array(p[:assignee_ids]).map(&:to_i)
        p.to_h.merge(assignee_ids: personnes.map(&:id) & ids)
      end
    end
  end
end
