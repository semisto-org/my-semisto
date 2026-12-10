module Academio
  # LES TÂCHES D'ACADEMY (2026-10-28, Michael) — « the place to be » pour gérer
  # les tâches au quotidien. Elles vivaient dans chaque session (onglet
  # « Tâches ») et dans le projet du pôle Academy : il fallait sortir de la
  # lentille pour les voir toutes. Elles sont rassemblées ici, par projet puis
  # par liste, et on les coche, on en ajoute, sans quitter Academy.
  #
  # Aucune donnée nouvelle : ce sont les to-dos des outils To-dos de ces
  # projets. Ajouter pose la tâche dans les « tâches libres » du projet choisi,
  # par `TodoComposer.add!` — la même naissance que partout ailleurs.
  #
  # 2026-10-28 (Michael, « pas d'avatars, pas de drag & drop, pas de nouvelle
  # liste ») — chaque projet se rend désormais avec LES LISTES DE L'ÉCRAN TÂCHES
  # (`todosets/_lists`, matière `TodosetBoard`) : avatars, glisser entre listes,
  # renommer, groupes, menus ···. `@taches_lentille` fait revenir chaque geste
  # ici (`todoset_screen_path`, `todoset_return_path`).
  class TasksController < InterfaceController
    self.interface_key = "academio"

    def index
      @taches_lentille = true
      @projects = projects
      @project = @projects.find { |p| p.id == params[:session_id].to_i } if params[:session_id].present?
      @mine = params[:filtre] == "miennes"
      # Les tâches d'Academy sont en React (`/app/academy/taches`) : la session est celle que `projects` a retrouvée
      # parmi les projets ouverts à la personne (jamais celle de la requête), le filtre seulement « miennes ».
      return if redirige_vers_react(session_id: @project&.id, filtre: (@mine ? "miennes" : nil))

      @boards = boards(@project ? [ @project ] : @projects)
      @people = current_hub.users.where(kind: "human").order(:first_name, :last_name).to_a
    end

    def create
      project = projects.find { |p| p.id == params[:project_id].to_i }
      raise ActiveRecord::RecordNotFound unless project

      root = Academio::SessionTasks.todoset!(project, creator: Current.user)
      list = root.loose_todolist!(creator: Current.user)
      TodoComposer.add!(list, creator: Current.user, attrs: todo_params, borner: false)
      redirect_to academio_tasks_path(session_id: params[:session_id].presence, filtre: params[:filtre].presence),
                  notice: t("flash.todos.added")
    rescue ActiveRecord::RecordInvalid => e
      redirect_to academio_tasks_path, alert: e.record.errors.full_messages.to_sentence
    end

    # « Nouvelle liste » sous un projet de la lentille. Une session qui n'a pas
    # encore d'outil Tâches le reçoit ici (comme « Activer les tâches » de son
    # onglet) ; la liste naît par `Todolist.add_to!`, la même porte que l'écran
    # To-dos et l'API.
    def create_list
      project = projects.find { |p| p.id == params[:project_id].to_i }
      raise ActiveRecord::RecordNotFound unless project
      return head :forbidden unless project.writable_by?(Current.user)

      todoset = Academio::SessionTasks.todoset!(project, creator: Current.user)
      p = params.require(:todolist).permit(:title, :description, :track_on_hill)
      Todolist.add_to!(todoset, creator: Current.user, title: p[:title], description: p[:description],
                                track_on_hill: p[:track_on_hill] == "1")
      redirect_to academio_tasks_path(session_id: params[:session_id].presence, filtre: params[:filtre].presence,
                                      anchor: "academio-tasks-project-#{project.id}"),
                  notice: t("flash.todolists.created")
    end

    private

    # Le projet du pôle Academy d'abord, puis les sessions actives, de la plus
    # proche à la plus lointaine. Le scope part de `accessible_projects` : on ne
    # voit que les projets qui nous sont ouverts.
    def projects
      @all_projects ||= begin
        maison = current_hub.poles.find_by(canonical_key: "academy")&.projet_maison
        sessions = accessible_projects.active.where(kind: "academy", is_template: false).to_a
        # Les dates viennent des séances (2026-11-27), repli sur la fiche.
        Project.preload_academy_session_bounds(sessions)
        sessions = sessions.sort_by { |s| [ s.academy_first_day || Date.new(9999), s.name ] }
        [ (accessible_projects.find_by(id: maison.id) if maison), *sessions ].compact.uniq
      end
    end

    # [[projet, TodosetBoard ou nil]] dans l'ordre des projets : les listes de
    # chaque outil Tâches, rendues par `todosets/_lists` — l'écran du projet,
    # avec tous ses gestes. Sans session choisie, un projet sans rien à faire
    # (aucune liste, ou aucune tâche à soi sous « Les miennes ») ne prend pas
    # de place ; la session choisie se montre toujours, outil absent compris
    # (« Nouvelle liste » l'installe).
    def boards(shown)
      mine = mine_todo_ids(shown) if @mine
      shown.filter_map do |project|
        todoset = Academio::SessionTasks.todoset(project)
        next (@project ? [ project, nil ] : nil) unless todoset

        board = TodosetBoard.new(todoset, show_completed_lists: completed_lists?(todoset), only_ids: mine)
        next [ project, board ] if @project
        next if board.lists.empty? && board.loose_todos.empty? && board.loose_done.empty?
        next if @mine && !board.any_filtered_todo?

        [ project, board ]
      end
    end

    # « Les miennes » : les tâches assignées à la personne, dans tous les projets
    # montrés, en une requête.
    def mine_todo_ids(shown)
      Recording.active.where(bucket_id: shown.map(&:id), recordable_type: "Todo")
               .where(recordable_id: TodoAssignment.where(user: Current.user).select(:todo_id))
               .pluck(:id).to_set
    end

    # #792 — « Afficher les listes terminées », retenu par personne et par outil
    # (la même clé que l'écran To-dos). La bascule nomme son outil
    # (`completed_lists_for`) : la page en porte plusieurs.
    def completed_lists?(todoset)
      key = "todoset:#{todoset.id}:completed_lists"
      if params[:completed_lists_for].to_s == todoset.id.to_s && %w[0 1].include?(params[:completed_lists])
        Current.user.remember_view_preference!(key, params[:completed_lists])
        return params[:completed_lists] == "1"
      end
      Current.user.view_preference(key) == "1"
    end

    def todo_params
      permis = params.require(:todo).permit(:title, :due_on, assignee_ids: [])
      # `borner: false` (la lentille confie à tout humain du hub) : le hub reste
      # la borne. Un id d'un autre hub, d'une IA ou inconnu est écarté ici, comme
      # `@people` (index) et `attributs_de_la_tache` côté API.
      demandes = Array(permis[:assignee_ids]).reject(&:blank?).map(&:to_i)
      permis.merge(assignee_ids: current_hub.users.where(kind: "human", id: demandes).pluck(:id))
    end
  end
end
