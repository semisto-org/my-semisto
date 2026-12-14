module Api
  module V1
    # v2 : l'onglet « Tâches » de l'Academy (`/app/academy/taches`), jumeau de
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
        projets = projets_de_la_lentille
        choisi = projets.find { |p| p.id == params[:session_id].to_i } if params[:session_id].present?
        miennes = params[:filtre] == "miennes"
        blocs = (choisi ? [ choisi ] : projets).filter_map { |p| bloc(p, choisi:, miennes:) }
        render json: AcademyTachesResource.new(
          { projets: projets, choisi: choisi, miennes: miennes, blocs: blocs, personnes: personnes }
        ).serialize
      end

      # « Ajouter une tâche » : la tâche tombe dans les tâches libres du projet
      # choisi, par `TodoComposer.add!`, comme en v1. Une session sans outil
      # Tâches le reçoit ici (`SessionTasks.todoset!`).
      def create
        projet = projets_de_la_lentille.find { |p| p.id == params[:project_id].to_i } or return render_not_found
        return render_error("read_only_project", :forbidden) unless projet.writable_by?(Current.user)

        racine = ::Academio::SessionTasks.todoset!(projet, creator: Current.user)
        liste = racine.loose_todolist!(creator: Current.user)
        tache = TodoComposer.add!(liste, creator: Current.user, attrs: attributs_de_la_tache, borner: false)
        render json: { tache: { id: tache.id, title: tache.title, project_id: projet.id } }, status: :created
      end

      # « Nouvelle liste » : comme `academio/tasks#create_list` en v1. Une session
      # sans outil Tâches le reçoit ici (`SessionTasks.todoset!`, qui crée l'outil
      # et la liste en un geste) ; la liste naît par `Todolist.add_to!`, la même
      # porte que l'écran To-dos et l'API. Le projet est l'un de ceux de l'onglet
      # (jamais un id libre) : sinon 404 ; sans droit d'écriture, 403.
      def create_list
        projet = projets_de_la_lentille.find { |p| p.id == params[:project_id].to_i } or return render_not_found
        return render_error("read_only_project", :forbidden) unless projet.writable_by?(Current.user)
        return render_error("title_required", :unprocessable_content, field: "title") if params[:title].to_s.squish.empty?

        description = params[:description].presence
        description = CorpsRicheAvecPieces.resoudre(description.to_s, user: Current.user, hub: Current.hub) if description
        todoset = ::Academio::SessionTasks.todoset!(projet, creator: Current.user)
        liste = Todolist.add_to!(todoset, creator: Current.user, title: params[:title].to_s.strip, description: description,
                                          track_on_hill: ActiveModel::Type::Boolean.new.cast(params[:track_on_hill]) || false)
        render json: { liste: { id: liste.id, title: liste.title, project_id: projet.id, todoset_id: todoset.id } }, status: :created
      rescue ApiDirectUpload::Refused => e
        render_error(e.code, :unprocessable_content, field: "description")
      end

      private

      # Comme la v1 : le projet du pôle Academy d'abord, puis les sessions
      # actives, de la plus proche à la plus lointaine.
      def projets_de_la_lentille
        @projets_de_la_lentille ||= begin
          maison = Current.hub.poles.find_by(canonical_key: "academy")&.projet_maison
          sessions = hub_academy_projects.includes(:training_type).to_a
          Project.preload_academy_session_bounds(sessions)
          sessions = sessions.sort_by { |s| [ s.academy_first_day || Date.new(9999), s.name ] }
          [ (accessible_projects.find_by(id: maison.id) if maison), *sessions ].compact.uniq
        end
      end

      # [projet, tâches] ou nil. Sans session choisie, un projet sans rien à faire
      # (aucune liste, ou aucune tâche à soi sous « Les miennes ») ne prend pas de
      # place ; la session choisie se montre toujours, outil absent compris.
      def bloc(projet, choisi:, miennes:)
        taches = TachesDuProjet.new(Current.user, projet, gestes: false).as_json
        todoset = taches[:todoset]
        return (choisi ? [ projet, taches ] : nil) unless todoset

        todoset = a_moi(todoset) if miennes
        taches = taches.merge(todoset: todoset)
        return [ projet, taches ] if choisi
        return nil if vide?(todoset)

        [ projet, taches ]
      end

      def vide?(todoset)
        todoset[:listes].empty? && todoset[:libres][:taches].empty? && todoset[:libres][:terminees].empty?
      end

      # « Les miennes » (v1 `only_ids`) : les tâches assignées à la personne ; une
      # liste sans tâche retenue disparaît.
      def a_moi(todoset)
        mienne = ->(t) { t[:assignees].any? { |a| a[:id] == Current.user.id } }
        garder = ->(ts) { ts.select(&mienne) }
        listes = todoset[:listes].filter_map do |l|
          groupes = l[:groupes].map { |g| g.merge(taches: garder.call(g[:taches])) }.reject { |g| g[:taches].empty? }
          liste = l.merge(taches: garder.call(l[:taches]), groupes: groupes, terminees: garder.call(l[:terminees]))
          liste unless liste[:taches].empty? && groupes.empty? && liste[:terminees].empty?
        end
        libres = todoset[:libres].merge(taches: garder.call(todoset[:libres][:taches]),
                                        terminees: garder.call(todoset[:libres][:terminees]))
        todoset.merge(listes: listes, libres: libres)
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
