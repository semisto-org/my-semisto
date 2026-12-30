class TodosController < ApplicationController
  include TodoLineFrame

  before_action :require_hub

  # 2e relecture #292 : un assigné qui ne voit pas le projet est refusé avant
  # toute écriture (l'écran n'offre que `assignable_users` ; ceci tient le forgé).
  rescue_from TodoComposer::NotProjectMembers do
    redirect_back fallback_location: root_path, alert: t("flash.todos.assignees_not_members")
  end
  after_action :poser_avertissement_absence, only: %i[create update bulk]

  # #598 — le formulaire de création porte désormais les MÊMES champs que la page
  # tâche (titre, assigné·e·s, échéance, notes, sous-tâches). Notes et sous-tâches
  # n'y arrivaient pas : il fallait créer la tâche, l'ouvrir, puis la remplir.
  def create
    # #649 — le conteneur d'une tâche est sa LISTE ou l'un de ses GROUPES :
    # « Ajouter une tâche » se rend sous chacun, et poste ici avec l'id du
    # conteneur. La route garde son nom (`todolist_todos`) — c'est la même
    # naissance, à un cran de profondeur près.
    # ISC-598 — troisième porte : la tâche LIBRE, postée depuis le bloc en tête
    # de l'outil SANS liste choisie (`todoset_todos_path`). Son conteneur est la
    # todolist système du todoset, composée au premier jet — la naissance de la
    # tâche, elle, reste EXACTEMENT la même.
    list = if params[:todoset_id]
      visible_recording!("Todoset", params[:todoset_id]).loose_todolist!(creator: Current.user)
    else
      visible_recording!(Recording::TODO_CONTAINER_TYPES, params[:todolist_id])
    end
    # #601 — « Répéter » : avec une échéance ET une règle, la tâche créée est la
    # SÉRIE (🔄), et sa première occurrence naît dans la foulée. Sans règle, rien
    # ne change — la tâche est `standalone`, exactement comme avant. La naissance
    # complète vit dans `TodoComposer.add!` (parité interface ↔ API).
    recording = TodoComposer.add!(list, creator: Current.user, attrs: todo_params,
                                        apres: params[:apres], en_tete: params[:en_tete])
    avertir_si_absents(recording.recordable)
    if params[:retour] == "session"
      # Refonte, étape 6 — ajoutée depuis l'onglet « Tâches » d'une session : on
      # y revient, la tâche à sa place dans la liste.
      redirect_back fallback_location: todoset_return_path(list.ancestor_todoset), notice: t("flash.todos.added")
    elsif params[:todoset_id]
      # ISC-598 — on revient au bloc de tête, champ vide et REFOCALISÉ
      # (`tache_libre`) : le jet en rafale est le geste du bloc, comme la
      # saisie en rafale est celui du pied de liste.
      redirect_to todoset_return_path(list.ancestor_todoset, q: params[:q].presence, display: params[:display].presence,
                    completed: params[:completed].presence, tache_libre: 1), notice: t("flash.todos.added")
    elsif params[:apres].present? || params[:en_tete].present?
      # T-f — insérée au milieu : on revient regarder la liste là où elle est,
      # sans rouvrir de formulaire (la rafale est le geste du PIED de liste).
      redirect_to todoset_return_path(list.ancestor_todoset, q: params[:q].presence, display: params[:display].presence,
                    completed: params[:completed].presence), notice: t("flash.todos.added")
    elsif params[:retour] == "todolist"
      # T-k — créée depuis la PAGE DE LISTE : on y reste, formulaire rouvert.
      redirect_to todolist_path(list.ancestor_todolist, nouvelle_tache: list.id), notice: t("flash.todos.added")
    else
      # On revient avec le formulaire de CETTE liste rouvert : chez eux il reste
      # ouvert après « Add this to-do », et la saisie en rafale est le geste
      # normal quand on remplit une liste.
      redirect_to todoset_return_path(list.ancestor_todoset, nouvelle_tache: list.id), notice: t("flash.todos.added")
    end
  end

  # #791 — les gestes GROUPÉS. Replanifier un chantier en décalant vingt dates
  # à la main est le geste le plus coûteux de l'outil ; c'est celui-ci qui le
  # remplace. Même forme que `VaultItemsController#bulk` (le précédent complet) :
  # une action nommée, une sélection relue par la visibilité, un compte rendu.
  #
  # Aucun geste n'est réinventé : chacun appelle le MÊME appel que sa version
  # unitaire (`move_to_list!`, `archive_with_children!`, `trash!`, les mêmes
  # écritures d'assignation). Une version groupée qui oublierait une garde
  # serait une porte dérobée sur les règles de l'outil.
  BULK_ACTIONS = TodoBulk::ACTIONS

  def bulk
    todoset = visible_recording!("Todoset", params[:todoset_id])
    op = BULK_ACTIONS.include?(params[:bulk_action]) ? params[:bulk_action] : nil
    selection = TodoBulk.selection(scope: visible_recordings, todoset: todoset, ids: params[:ids])

    return redirect_to(todoset_path(todoset), alert: t("flash.todos.bulk_empty")) if op.nil? || selection.empty?

    # Règle Michael du 2026-08-05 : une mise à la corbeille se CONFIRME. En
    # masse plus encore qu'à l'unité — vingt tâches perdues d'un clic.
    if op == "trash" && params[:confirmed] != "1"
      return redirect_to todoset_path(todoset), alert: t("flash.todos.bulk_trash_needs_confirmation")
    end

    target = visible_recording!(Recording::TODO_CONTAINER_TYPES, params[:target_id]) if op == "move"
    batch = TodoBulk.new(selection: selection, actor: Current.user)
    count = batch.call(op, assignee_ids: params[:assignee_ids], due_on: params[:due_on],
                         days: params[:days], target: target)
    avertir_absents(batch.absents)

    redirect_to todoset_path(todoset), notice: t("flash.todos.bulk_#{op}", count: count)
  end

  # ISC-613 — le drag & drop des tâches. Même forme que `subtasks#reorder`
  # (ISC-126) : le client PATCHe l'ordre COMPLET du conteneur, relu du DOM
  # vivant — jamais deviné ici. Étendu de l'ADOPTION : un id qui appartient à
  # un AUTRE conteneur est d'abord déménagé par `move_to_list!` (les gardes du
  # geste « Déplacer » T-g : visibilité, types conteneurs, bucket suivi), puis
  # positionné. Un lâcher inter-listes = deux appels (l'arrivée qui adopte, le
  # départ qui se renumérote) — chacun idempotent, l'ordre d'arrivée est sûr.
  def reorder
    container = visible_recording!(Recording::TODO_CONTAINER_TYPES, params[:todolist_id])
    TodoComposer.reorder!(container, reorder_params, scope: visible_recordings, actor: Current.user)
    head :no_content
  end

  # 2026-08-28 — GLISSER POUR IMBRIQUER : la tâche déposée devient une
  # sous-tâche de celle qui l'accueille. Les règles vivent sur le modèle
  # (`Recording#nest_under_todo!`) ; ici on ne fait que résoudre deux ids dans
  # la portée de qui demande, et choisir la réponse.
  #
  # La réponse EST la confirmation : la ligne déplacée s'en va (`remove`), la
  # ligne d'accueil se rejoue avec son TIROIR OUVERT sur la nouvelle sous-tâche.
  # On voit donc où la tâche a atterri, à l'endroit exact où on l'a lâchée —
  # pas de toast, pas de rechargement, et le tiroir sert de preuve.
  def nest
    todo = visible_recording!("Todo", params[:id])
    host = visible_recording!("Todo", params.require(:host_id))
    todo.nest_under_todo!(host, actor: Current.user)

    respond_to do |format|
      format.turbo_stream do
        @todoset = host.ancestor_todoset
        @subtask_counts = Recording.subtask_counts_for([ host.id ])
        @comment_counts = Recording.comment_counts_for([ host.id ])
        @force_drawer = host.id  # le tiroir s'ouvre sur ce qui vient d'arriver
        @landed = todo.id        # …et la ligne arrivée pulse une fois
        render turbo_stream: [
          turbo_stream.remove("todo_line_#{todo.id}"),
          turbo_stream.replace("todo_line_#{host.id}",
            partial: "todosets/todo_line", locals: { todo: host })
        ]
      end
      format.html { redirect_back fallback_location: todo_path(host) }
    end
  rescue ArgumentError => e
    # Une règle du modèle qui refuse n'est pas une erreur serveur : l'écran
    # n'aurait pas dû proposer la cible, et le client remet la ligne d'où elle
    # vient. On le dit en clair plutôt qu'en 500.
    render json: { error: e.message }, status: :unprocessable_entity
  end

  # Le geste INVERSE — une sous-tâche ressort au rang de tâche, dans la liste de
  # son porteur. Sans lui, imbriquer serait une porte à sens unique.
  def unnest
    todo = visible_recording!("Todo", params[:id])
    host = todo.parent
    list = params[:list_id] ? visible_recording!(Recording::TODO_CONTAINER_TYPES, params[:list_id]) : host&.parent
    todo.unnest_to_list!(list, actor: Current.user)

    respond_to do |format|
      format.turbo_stream do
        @todoset = list.ancestor_todoset
        @subtask_counts = Recording.subtask_counts_for([ host.id, todo.id ])
        @comment_counts = Recording.comment_counts_for([ host.id, todo.id ])
        @landed = todo.id
        # DEUX flux, et le second est celui qu'on avait oublié : la ligne
        # promue doit REPARAÎTRE dans sa liste. Sans lui, la sous-tâche
        # quittait le tiroir et n'apparaissait nulle part — « où est passée ma
        # tâche ? » jusqu'au rechargement. Elle atterrit au pied de la liste,
        # là où le modèle vient de la poser, et pulse une fois comme toute
        # ligne qui arrive.
        render turbo_stream: [
          turbo_stream.replace("todo_line_#{host.id}",
            partial: "todosets/todo_line", locals: { todo: host }),
          turbo_stream.append("todo_container_#{list.id}",
            partial: "todosets/todo_line", locals: { todo: todo })
        ]
      end
      format.html { redirect_back fallback_location: todo_path(todo) }
    end
  rescue ArgumentError => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  # Page tâche (design « Projet et homepage ») : détails éditables + sous-tâches + commentaires.
  def show
    @todo = visible_recording!("Todo", params[:id])
    # La page d'une tâche vit dans l'app React (`RedirectionReact`), sauf pour une session Academy, une tâche que
    # l'écran React ne lit pas (sous-tâche d'une carte, second outil Tâches), la prise d'identité et `?ancienne=1`.
    return if redirige_outil_vers_react(@todo)

    @subtasks = @todo.children.where(recordable_type: "Todo").active.order(:position, :created_at)
    @comments = @todo.comments.includes(:recordable, :creator).order(:created_at)
    @members = @todo.bucket.people_candidates # #876 — jamais Nova, jamais vide
    # #601 — la page d'une SÉRIE montre ses occurrences ; celle d'une occurrence
    # renvoie à sa série. Rien d'autre ne distingue les deux écrans.
    @series_instances = TodoSeries.new(@todo.recordable).instances if @todo.recordable.series?
  end

  # Sans `params[:todo]` → bascule l'état d'achèvement (la case de la liste).
  # Avec `params[:todo]` → édition d'un champ (titre, échéance, notes, assigné·e·s).
  def update
    recording = visible_recording!("Todo", params[:id])
    todo = recording.recordable
    if params[:todo].present?
      p = detail_params
      # Parité interface ↔ API — l'édition par clé présente (plage, notes,
      # assignés, guetteurs, sous-tâches, récurrence, case « fait ») vit dans
      # `TodoComposer.revise!`.
      TodoComposer.revise!(recording, p, actor: Current.user)
      avertir_si_absents(todo) if p.key?(:assignee_ids)
      if params[:contexte] == "todoset"
        # TF-a — enregistrée depuis le CADRE de sa ligne, l'édition répond par
        # le remplacement du cadre : la ligne à jour, en place, formulaire
        # refermé. Une redirection perdrait le cadre quand l'enregistrement
        # vient d'ACCOMPLIR la tâche (elle part sous le pli — absente de la
        # réponse, Turbo garderait le formulaire périmé).
        if todo_line_frame?(recording)
          render_todo_line_frame(recording)
          return
        end
        # L'édition inline (T-d) revient à la LISTE, sur l'état de vue qu'on
        # avait — et sans `edition`, sinon le formulaire se rouvrirait. Un
        # `redirect_back` ramènerait le referer AVEC le paramètre : la boucle.
        redirect_to todoset_return_path(recording.ancestor_todoset, q: params[:q].presence,
                      display: params[:display].presence, completed: params[:completed].presence),
                    notice: t("flash.todos.updated")
      else
        # ISC-126 — une SOUS-TÂCHE s'édite depuis la fiche de son parent (carte
        # ou to-do) : on revient d'où l'on vient, plutôt que de sauter sur la
        # page propre de la sous-tâche. Depuis la fiche to-do, c'est identique.
        redirect_back fallback_location: todo_path(recording), notice: t("flash.todos.updated")
      end
    else
      todo.completed? ? todo.reopen! : todo.complete!(by: Current.user)
      # TF-a — cocher depuis une LIGNE ne bouge pas l'écran : quand la requête
      # vient d'un cadre de ligne (en-tête Turbo-Frame), on REMPLACE le cadre
      # par la ligne à jour. Redirigée, une tâche qui vient d'être accomplie
      # partirait sous le pli : le cadre serait ABSENT de la réponse et Turbo
      # garderait la ligne périmée. Le remplacement la montre cochée, en place —
      # leur remote ; le pli s'applique au prochain chargement. Les autres
      # chemins (page tâche, sous-tâches, sans JS) gardent la redirection.
      if todo_line_frame?(recording)
        render_todo_line_frame(recording)
      elsif (parent = recording.parent) && todo_line_frame?(parent)
        # LE TIROIR DES SOUS-TÂCHES (2026-08-28) — la case cochée est celle d'une SOUS-tâche, dans le
        # tiroir ouvert sous la ligne de son parent. Le cadre à rejouer est donc
        # celui du PARENT : le tiroir se redessine coché, sa pastille « fait /
        # total » se recompte, et l'écran ne bouge pas. Sans cette branche, Turbo
        # cherchait `todo_line_<sous-tâche>` dans une réponse qui ne le porte pas.
        render_todo_line_frame(parent)
      elsif turbo_frame_request_id == "my-tasks-popup-content"
        # #784 — cochée depuis la POPUP « Mes tâches » : on revient sur le
        # CONTENU de la popup, que Turbo remet dans sa frame. Une redirection
        # vers la tâche renverrait un écran qui ne porte pas cette frame, et la
        # popup se viderait sous les doigts — même raison que les deux branches
        # au-dessus, autre surface.
        redirect_to my_tasks_popup_path(
          { tab: params[:tab].presence, q: params[:q].presence, completed: params[:completed].presence }.compact)
      else
        redirect_back fallback_location: todo_path(recording)
      end
    end
  end

  private

  # #823 — « Out of Office » : l'avertissement DOUX. Qui assigne une tâche à
  # quelqu'un d'absent l'apprend tout de suite, et la tâche est assignée quand
  # même — l'absence informe, elle n'interdit pas. C'est aussi pour ça que ça se
  # dit APRÈS coup, en flash, et pas en garde avant l'enregistrement : refuser
  # l'assignation obligerait à revenir la poser au retour, ce que personne ne
  # fait.
  #
  # Le message est mis DE CÔTÉ ici, pas posé en flash tout de suite : selon le
  # chemin, cette action redirige (le flash a un écran pour s'afficher) ou
  # répond par un turbo_stream qui remplace une seule ligne (il n'en a pas).
  # Un `flash[:alert]` persistant sur ce second chemin ne s'afficherait pas
  # maintenant — il ressortirait à la navigation SUIVANTE, sur un écran sans
  # rapport. `poser_avertissement_absence` tranche sur la réponse réelle.
  def avertir_si_absents(todo) = avertir_absents(TodoComposer.absent_assignees(todo))

  def avertir_absents(absent)
    return if absent.empty?

    @avertissement_absence = t("flash.todos.assignee_away",
                               names: absent.map(&:display_name).to_sentence,
                               count: absent.size,
                               on: l(absent.first.away_return_on, format: :short))
  end

  # Posé seulement si la réponse REDIRIGE. `flash[:alert]` coexiste alors avec le
  # `redirect_to … notice:` de l'action : l'écran montre le succès ET la nuance.
  def poser_avertissement_absence
    flash[:alert] = @avertissement_absence if @avertissement_absence.present? && response.redirect?
  end

  # ISC-613 — le contrat du drag : `{ order: [ { id, position } ] }`, comme les
  # sous-tâches.
  def reorder_params
    params.permit(order: [ :id, :position ]).fetch(:order, []).map(&:to_h)
  end

  def todo_params
    params.require(:todo).permit(:title, :due_on, :notes, :recurrence, :recurrence_until,
                                 assignee_ids: [], subtask_titles: [], completion_watcher_ids: [],
                                 subtask_assignee_ids: [], subtask_due_ons: [])
  end

  def detail_params
    params.require(:todo).permit(:title, :due_on, :notes, :recurrence, :recurrence_until, :completed,
                                 assignee_ids: [], subtask_titles: [], completion_watcher_ids: [],
                                 subtask_assignee_ids: [], subtask_due_ons: [], subtasks: {})
  end
end
