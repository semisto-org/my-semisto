require "test_helper"

class TodosWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @set = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
  end

  test "add a list, add a todo, then complete it" do
    assert_difference -> { Todolist.count }, 1 do
      post todoset_todolists_path(@set), params: { todolist: { title: "Sprint" } }
    end
    list = Recording.where(recordable_type: "Todolist").order(:created_at).last

    assert_difference -> { Todo.count }, 1 do
      post todolist_todos_path(list), params: { todo: { title: "Planter le sureau", due_on: Date.current } }
    end
    todo = Recording.where(recordable_type: "Todo").order(:created_at).last
    assert_not todo.recordable.completed?

    get todoset_path(@set, ancienne: 1)
    assert_response :success
    assert_match "Planter le sureau", response.body

    patch todo_path(todo)
    assert todo.recordable.reload.completed?
  end

  test "task page shows details and edits due date, notes, assignee, subtask and comment" do
    post todoset_todolists_path(@set), params: { todolist: { title: "Sprint" } }
    list = Recording.where(recordable_type: "Todolist").order(:created_at).last
    post todolist_todos_path(list), params: { todo: { title: "Relever les contraintes" } }
    todo = Recording.where(recordable_type: "Todo").order(:created_at).last

    # La page tâche s'affiche (nouvel écran, design « Tâche 1 »).
    get todo_path(todo, ancienne: 1)
    assert_response :success
    assert_select "h1", text: "Relever les contraintes"

    # Édition d'un champ : échéance.
    patch todo_path(todo), params: { todo: { due_on: "2026-07-15" } }
    assert_equal Date.new(2026, 7, 15), todo.recordable.reload.due_on

    # Notes (ActionText) + assignation.
    patch todo_path(todo), params: { todo: { notes: "<div>Voir le cadastre.</div>" } }
    assert_match "cadastre", todo.recordable.reload.notes.to_plain_text
    patch todo_path(todo), params: { todo: { assignee_ids: [ @user.id, "" ] } }
    assert_includes todo.recordable.reload.assignees, @user

    # Sans params[:todo] → bascule l'achèvement (rétro-compat).
    patch todo_path(todo)
    assert todo.recordable.reload.completed?

    # Sous-tâche + commentaire vivent sur la page tâche.
    assert_difference -> { Todo.count }, 1 do
      post todo_subtasks_path(todo), params: { todo: { title: "Sous-tâche 1" } }
    end
    assert_difference -> { Comment.count }, 1 do
      post todo_comments_path(todo), params: { comment: { body: "Bien vu." } }
    end

    # Boost sur la tâche (ISC-183) — visible sur la page tâche (design « Give X a Boost »).
    assert_difference -> { Boost.where(boostable: todo).count }, 1 do
      post boosts_path, params: { recording_id: todo.id, content: "🔥" }
    end
    get todo_path(todo, ancienne: 1)
    assert_match "🔥", response.body

    # ISC-185 — boost écrit plafonné à 16 caractères (décision Michael 2026-06-30).
    post boosts_path, params: { recording_id: todo.id, content: "a" * 30 }
    assert_equal 16, Boost.where(boostable: todo).order(:created_at).last.content.length
    assert_not Boost.new(content: "a" * 17).valid?
  end

  # 1077 — assigner + échéance directement à la création (picker dans le form d'ajout).
  test "crée une tâche avec assignés et échéance à la création" do
    @project.project_memberships.create!(user: users(:two))
    post todoset_todolists_path(@set), params: { todolist: { title: "Sprint" } }
    list = Recording.where(recordable_type: "Todolist").order(:created_at).last

    due = Date.current + 3
    assert_difference -> { Todo.count }, 1 do
      post todolist_todos_path(list), params: { todo: {
        title: "Tailler les fruitiers", due_on: due, assignee_ids: [ users(:two).id ]
      } }
    end
    todo = Recording.where(recordable_type: "Todo").order(:created_at).last.recordable
    assert_equal due, todo.due_on
    assert_includes todo.assignees, users(:two)

    # Le form d'ajout expose bien le picker d'assignés + l'échéance.
    get todoset_path(@set, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=todo-add-form] [data-testid=todo-add-assignees]", 1
    assert_select "[data-testid=todo-add-form] [data-testid=todo-add-due]", 1
  end

  # #598 — le formulaire de création porte désormais les MÊMES champs que la page
  # tâche. Notes et sous-tâches n'y arrivaient pas : il fallait créer la tâche,
  # l'ouvrir, puis la remplir — trois écrans pour une intention.
  test "la création porte notes, sous-tâches, assignés et échéance" do
    @project.project_memberships.create!(user: users(:two))
    post todoset_todolists_path(@set), params: { todolist: { title: "Sprint" } }
    list = Recording.where(recordable_type: "Todolist").order(:created_at).last
    due = Date.current + 5

    # 1 tâche + 2 sous-tâches : la rangée vide n'en crée aucune.
    assert_difference -> { Todo.count }, 3 do
      post todolist_todos_path(list), params: { todo: {
        title: "  Tailler les fruitiers  ", due_on: due,
        assignee_ids: [ "", users(:two).id ],
        notes: "<div>Sécateur affûté, échelle sortie.</div>",
        subtask_titles: [ "Affûter le sécateur", "   ", "Sortir l'échelle" ]
      } }
    end

    recording = Recording.where(recordable_type: "Todo", parent: list).order(:created_at).last
    todo = recording.recordable
    assert_equal "Tailler les fruitiers", recording.title
    assert_equal due, todo.due_on
    assert_includes todo.assignees, users(:two)
    assert_match "Sécateur affûté", todo.notes.to_plain_text

    enfants = recording.children.where(recordable_type: "Todo").order(:position)
    assert_equal [ "Affûter le sécateur", "Sortir l'échelle" ], enfants.map(&:title),
      "une rangée laissée vide ne doit pas créer une sous-tâche sans titre"
    assert_equal [ 0, 1 ], enfants.map(&:position)
    assert enfants.all? { |e| e.recordable_type == "Todo" },
      "une sous-tâche est un Recording enfant, comme depuis la fiche — pas une table parallèle"
  end

  test "une création « titre seul » fonctionne toujours" do
    post todoset_todolists_path(@set), params: { todolist: { title: "Sprint" } }
    list = Recording.where(recordable_type: "Todolist").order(:created_at).last

    assert_difference -> { Todo.count }, 1 do
      post todolist_todos_path(list), params: { todo: { title: "Relever les contraintes" } }
    end

    recording = Recording.where(recordable_type: "Todo", parent: list).order(:created_at).last
    assert_equal "Relever les contraintes", recording.title
    assert_nil recording.recordable.due_on
    assert_empty recording.children
    assert_empty recording.recordable.assignees
  end

  # ── « Filter… » sur To-dos (relevé sur le Basecamp de Michael) ─────────────
  #
  # Basecamp pose ce champ sur CHACUN de ses écrans de liste. Sur une structure
  # imbriquée, filtrer les seules tâches ne suffit pas : il faut décider ce que
  # devient la liste qui les porte.

  def liste(titre)
    Recording.compose!(bucket: @project, creator: @user, parent: @set,
                       recordable: Todolist.new, title: titre)
  end

  def tache(liste, titre)
    Recording.compose!(bucket: @project, creator: @user, parent: liste,
                       recordable: Todo.new, title: titre)
  end

  test "le filtre ne garde que les tâches qui correspondent" do
    prep = liste("Préparation du terrain")
    tache(prep, "Commander le paillage")
    tache(prep, "Tracer les lignes")

    get todoset_path(@set, q: "paillage", ancienne: 1)

    assert_match "Commander le paillage", response.body
    assert_no_match "Tracer les lignes", response.body
  end

  test "une liste trouvée par son TITRE reste entière" do
    prep = liste("Paillage et arrosage")
    tache(prep, "Commander le paillage")
    tache(prep, "Tracer les lignes")

    get todoset_path(@set, q: "paillage", ancienne: 1)

    # On cherchait la LISTE : la réduire à sa seule ligne correspondante
    # donnerait une liste amputée de ce qu'on voulait justement consulter.
    assert_match "Tracer les lignes", response.body
  end

  test "une liste sans correspondance disparaît au lieu de laisser un en-tête vide" do
    prep = liste("Préparation du terrain")
    tache(prep, "Commander le paillage")
    autre = liste("Plantation d'automne")
    tache(autre, "Creuser les trous")

    get todoset_path(@set, q: "paillage", ancienne: 1)

    assert_match "Préparation du terrain", response.body
    assert_no_match "Plantation d'automne", response.body,
      "un en-tête de liste vide ne dit rien à personne"
  end

  # MIS À JOUR le 2026-08-03 (#583). Ce test interrogeait le bouton GLOBAL
  # « masquer les accomplies » et son paramètre `hide_completed`. Les deux ont
  # disparu : mesuré chez eux (VISUAL-SPEC §15), le geste est PAR LISTE et se
  # rend en ligne repliée au pied de chacune, avec `completed[]=<id>` dans
  # l'URL. Ce que le test protégeait reste vrai mot pour mot — filtrer ne doit
  # pas replier sous les doigts ce qu'on venait de déplier, et déplier ne doit
  # pas effacer le filtre.
  test "le filtre et le dépli des accomplies se composent" do
    prep = liste("Préparation du terrain")
    tache(prep, "Commander le paillage")
    tache(prep, "Étaler le paillage").recordable.complete!(by: @user)

    get todoset_path(@set, q: "paillage", completed: [ prep.id.to_s ], ancienne: 1)

    assert_response :success
    # Le dépli conserve le filtre…
    assert_select "[data-testid=todolist-completed-toggle-#{prep.id}][href*=?]", "q=paillage"
    # …et « effacer le filtre » conserve le dépli.
    assert_select "[data-testid=todoset-filter-clear][href*=?]", "completed"
    # Le champ de filtre repart avec le dépli en champ caché — un tableau se
    # conserve élément par élément, pas en une valeur unique.
    assert_select "input[type=hidden][name='completed[]'][value=?]", prep.id.to_s
  end

  test "un filtre sans résultat le dit" do
    prep = liste("Préparation du terrain")
    tache(prep, "Commander le paillage")

    get todoset_path(@set, q: "zzzz", ancienne: 1)

    assert_match I18n.t("ui.aucun_resultat_filtre"), response.body
    # Relevé chez eux (« No matches found ») : ils expliquent que filtrer n'est
    # pas chercher. Sans ça on croit que la chose n'existe pas.
    assert_match I18n.t("ui.filtre_vs_recherche"), response.body
  end

  # Parité Basecamp (relevé 2026-08-01, `nav.filter`) : chez eux « New list » est
  # un bouton EN TÊTE d'écran. Chez nous la création vivait tout en bas, sous
  # toutes les listes — avec cinq listes longues, créer la sixième demandait de
  # faire défiler l'écran entier.
  test "« Nouvelle liste » est en tête d'écran, avant les listes" do
    liste("Préparation du terrain")

    get todoset_path(@set, ancienne: 1)
    assert_response :success

    body = response.body
    bouton = body.index('data-testid="todoset-new-list"')
    premiere_liste = body.index("Préparation du terrain")

    assert bouton, "le bouton « Nouvelle liste » doit exister en tête"
    assert premiere_liste, "la liste doit être rendue"
    assert bouton < premiere_liste,
      "le bouton de création doit précéder les listes — sinon il faut tout faire défiler pour l'atteindre"
  end

  test "l'état vide porte son action de création" do
    get todoset_path(@set, ancienne: 1)
    assert_response :success

    # Un état vide qui DÉCRIT la procédure au lieu de l'OFFRIR laisse
    # l'utilisateur exactement là où il était.
    assert_select "[data-testid=empty-action]", 1
  end

  test "le formulaire de création reste atteignable sans JavaScript" do
    # Le repli est une amélioration progressive : le panneau n'est jamais `hidden`
    # dans le HTML servi, sinon la création dépendrait du JS.
    get todoset_path(@set, ancienne: 1)
    assert_select "[data-disclosure-target=panel]:not([hidden])", 1
    assert_select "form[action=?]", todoset_todolists_path(@set)
  end

  # ── ISC-888 — UNE SEULE VUE, ET LA VUE EN CARTES EN SOMMEIL ────────────────
  #
  # Ces trois bancs prouvaient la bascule « Voir comme… ». Ils prouvent
  # maintenant sa DISPARITION, plutôt que de disparaître avec elle : sans eux,
  # rien n'empêcherait une passe future de la ressusciter par accident, ni un
  # `?display=cards` resté dans un signet de réveiller un écran dont Michael a
  # décidé le 2026-09-02 qu'il n'existait plus.
  test "« Voir comme… » a quitté l'en-tête : la vue en liste est la seule" do
    prep = liste("Préparation du terrain")
    tache(prep, "Commander le paillage")

    get todoset_path(@set, ancienne: 1)
    assert_select "[data-testid=todoset-cards]", 0, "une seule vue, la liste"
    assert_select "[data-testid=todoset-display-cards]", 0, "le sélecteur a quitté l'en-tête"
    assert_select "[data-testid=todoset-display-list]", 0
    assert_no_match(/#{Regexp.escape(I18n.t("ui.todoset_view_as"))}/, response.body,
      "le libellé « Voir comme… » ne doit plus être rendu")
    assert_match "Commander le paillage", response.body
  end

  test "un ?display=cards resté dans un signet ne ressuscite pas la vue en cartes" do
    prep = liste("Préparation du terrain")
    tache(prep, "Commander le paillage")

    get todoset_path(@set, display: "cards", ancienne: 1)
    assert_response :success
    assert_select "[data-testid=todoset-cards]", 0,
      "le paramètre d'URL ne réveille pas un écran mis en sommeil"
    assert_match "Commander le paillage", response.body, "la liste, elle, est bien là"
  end

  test "une préférence « cartes » posée AVANT la mise en sommeil ne décide plus" do
    liste("Préparation du terrain")
    # La préférence par personne et par écran existe encore en base : elle a été
    # posée du temps où le sélecteur existait. Elle ne doit plus rien gouverner.
    @user.remember_view_preference!("todoset:#{@set.id}", "cards")

    get todoset_path(@set, ancienne: 1)
    assert_select "[data-testid=todoset-cards]", 0,
      "un réglage qu'aucun écran n'offre plus ne décide pas en coulisse"
  end

  test "le filtre reste vivant sur la vue en liste" do
    prep = liste("Préparation du terrain")
    tache(prep, "Commander le paillage")
    tache(prep, "Réserver la remorque")

    get todoset_path(@set, q: "paillage", ancienne: 1)
    assert_match "Commander le paillage", response.body
    assert_no_match(/Réserver la remorque/, response.body,
      "un écran qui ignore le filtre montre autre chose que ce qu'on a demandé")
  end

  # Leur formulaire de nouvelle liste porte une DESCRIPTION et « Track this list
  # on the Hill Chart ». Chez nous `has_rich_text :description` était déjà sur le
  # modèle — rien ne l'écrivait ni ne l'affichait.
  test "une liste porte une description, écrite à la création et affichée" do
    assert_select_form_absent = nil # (lisibilité : voir l'assertion ci-dessous)

    get todoset_path(@set, ancienne: 1)
    assert_select "[data-testid=todolist-description]", 1, "le champ description doit être au formulaire"

    post todoset_todolists_path(@set), params: { todolist: {
      title: "Préparation du terrain", description: "<div>Tout ce qui doit être fait avant les plants.</div>" } }
    list = Recording.where(recordable_type: "Todolist").order(:created_at).last
    assert_match "avant les plants", list.recordable.description.to_s

    get todoset_path(@set, ancienne: 1)
    assert_select "[data-testid=todolist-description-text]", 1
    assert_match "avant les plants", response.body
  end

  test "le suivi sur la colline se décide dès la création" do
    get todoset_path(@set, ancienne: 1)
    assert_select "[data-testid=todolist-track-on-create]", 1

    post todoset_todolists_path(@set), params: { todolist: { title: "Montée", track_on_hill: "1" } }
    list = Recording.where(recordable_type: "Todolist").order(:created_at).last

    assert list.recordable.tracked_on_hill?, "la case cochée doit poser le suivi"
    assert_equal Todolist::HILL_START, list.recordable.hill_position
    assert list.recordable.hill_color.present?, "une couleur stable est assignée au premier suivi"
  end

  test "sans la case, la liste n'est pas suivie" do
    post todoset_todolists_path(@set), params: { todolist: { title: "Ordinaire" } }
    list = Recording.where(recordable_type: "Todolist").order(:created_at).last
    assert_not list.recordable.tracked_on_hill?
  end

  test "renommer une liste et changer sa description" do
    prep = liste("Préparation")

    patch rename_todolist_path(prep), params: { todolist: {
      title: "Préparation du terrain", description: "<div>Avant les plants.</div>" } }
    assert_redirected_to todoset_path(@set)

    prep.reload
    assert_equal "Préparation du terrain", prep.title
    assert_match "Avant les plants", prep.recordable.description.to_s
  end

  # T-d — l'édition INLINE (VISUAL-SPEC §17). Le formulaire posté depuis la
  # liste porte `contexte=todoset` : on revient à la LISTE, pas à la page tâche,
  # et sans le paramètre `edition` — sinon le formulaire se rouvrirait en boucle.
  test "l'édition inline met tout à jour et revient à la liste, formulaire refermé" do
    post todoset_todolists_path(@set), params: { todolist: { title: "Sprint" } }
    list = Recording.where(recordable_type: "Todolist").order(:created_at).last
    post todolist_todos_path(list), params: { todo: { title: "Relever les contraintes" } }
    todo = Recording.where(recordable_type: "Todo").order(:created_at).last

    assert_difference -> { Todo.count }, 2 do
      patch todo_path(todo), params: { contexte: "todoset",
        todo: { title: "Relever les contraintes du sol", due_on: "2026-09-15",
                notes: "<div>Voir l'analyse.</div>", assignee_ids: [ "", @user.id ],
                subtask_titles: [ "", "Prélever un échantillon", "Envoyer au labo" ] } }
    end
    assert_redirected_to todoset_path(@set)

    todo.reload
    assert_equal "Relever les contraintes du sol", todo.title
    assert_equal Date.new(2026, 9, 15), todo.recordable.due_on
    assert_match "analyse", todo.recordable.notes.to_plain_text
    assert_equal [ @user.id ], todo.recordable.assignee_ids
    assert_equal [ "Prélever un échantillon", "Envoyer au labo" ],
      todo.children.where(recordable_type: "Todo").active.order(:position).map(&:title),
      "les sous-tâches nouvelles se composent par la spine, comme à la création"
  end

  test "l'édition inline préserve l'état de vue — filtre, affichage, déplis" do
    post todoset_todolists_path(@set), params: { todolist: { title: "Sprint" } }
    list = Recording.where(recordable_type: "Todolist").order(:created_at).last
    post todolist_todos_path(list), params: { todo: { title: "Semer" } }
    todo = Recording.where(recordable_type: "Todo").order(:created_at).last

    patch todo_path(todo), params: { contexte: "todoset", q: "Semer", display: "list",
      completed: [ list.id.to_s ], todo: { title: "Semer les engrais verts" } }

    assert_redirected_to todoset_path(@set, q: "Semer", display: "list", completed: [ list.id.to_s ])
  end

  # T-f — INSÉRER une tâche au milieu (VISUAL-SPEC §17). L'ordre d'une liste
  # devient `position, created_at` (NULLS LAST natif Postgres — le précédent des
  # sous-tâches) : une liste jamais insérée garde son ordre de création, et la
  # PREMIÈRE insertion renumérote la liste par created_at avant de s'y glisser.
  test "insérer après une ligne : la tâche naît À CETTE position" do
    post todoset_todolists_path(@set), params: { todolist: { title: "Sprint" } }
    list = Recording.where(recordable_type: "Todolist").order(:created_at).last
    %w[Alpha Bravo Charlie].each { |t| post todolist_todos_path(list), params: { todo: { title: t } } }
    bravo = Recording.where(recordable_type: "Todo").find_by(title: "Bravo")

    post todolist_todos_path(list), params: { apres: bravo.id, todo: { title: "Insérée" } }
    assert_redirected_to todoset_path(@set)

    todos = list.children.where(recordable_type: "Todo").active.order(:position, :created_at)
    assert_equal %w[Alpha Bravo Insérée Charlie], todos.map(&:title),
      "la tâche insérée vient APRÈS Bravo, AVANT Charlie"

    # La racine des Tâches mène à React : la page v1 se lit en `?ancienne=1`.
    get response.location, params: { ancienne: 1 }
    corps = response.body
    assert corps.index("Bravo") < corps.index("Insérée"), "à l'écran aussi"
    assert corps.index("Insérée") < corps.index("Charlie")
  end

  test "l'insertion renumérote une liste legacy (positions vides), puis s'y glisse" do
    post todoset_todolists_path(@set), params: { todolist: { title: "Sprint" } }
    list = Recording.where(recordable_type: "Todolist").order(:created_at).last
    # Des tâches SANS position — composées directement, comme les données d'avant.
    anciennes = %w[Un Deux Trois].map do |t|
      Recording.compose!(bucket: @project, creator: @user, parent: list,
                         recordable: Todo.new, title: t)
    end
    assert anciennes.all? { |t| t.position.nil? }, "prémisse : le legacy n'a pas de positions"

    post todolist_todos_path(list), params: { apres: anciennes[0].id, todo: { title: "Glissée" } }

    todos = list.children.where(recordable_type: "Todo").active.order(:position, :created_at)
    assert_equal %w[Un Glissée Deux Trois], todos.map(&:title)
    assert_equal [ 0, 1, 2, 3 ], todos.map(&:position),
      "la première insertion numérote TOUTE la liste — l'ordre de création devient explicite"
  end

  test "l'ajout au pied d'une liste legacy reste dernier, sans position" do
    post todoset_todolists_path(@set), params: { todolist: { title: "Sprint" } }
    list = Recording.where(recordable_type: "Todolist").order(:created_at).last
    Recording.compose!(bucket: @project, creator: @user, parent: list,
                       recordable: Todo.new, title: "Ancienne")

    post todolist_todos_path(list), params: { todo: { title: "Récente" } }

    todos = list.children.where(recordable_type: "Todo").active.order(:position, :created_at)
    assert_equal %w[Ancienne Récente], todos.map(&:title),
      "sans insertion, l'ordre de création suffit — pas de renumérotation prématurée"
    assert_nil todos.last.position,
      "positionner le seul ajout enverrait la nouvelle AVANT les anciennes (NULLS LAST)"
  end

  test "l'ajout au pied d'une liste numérotée prend la position suivante" do
    post todoset_todolists_path(@set), params: { todolist: { title: "Sprint" } }
    list = Recording.where(recordable_type: "Todolist").order(:created_at).last
    %w[A B].each { |t| post todolist_todos_path(list), params: { todo: { title: t } } }
    premiere = Recording.where(recordable_type: "Todo").find_by(title: "A")
    post todolist_todos_path(list), params: { apres: premiere.id, todo: { title: "X" } }

    post todolist_todos_path(list), params: { todo: { title: "Fin" } }

    todos = list.children.where(recordable_type: "Todo").active.order(:position, :created_at)
    assert_equal %w[A X B Fin], todos.map(&:title)
    assert_equal 3, todos.last.position, "après la plus grande position, pas au petit bonheur"
  end

  # T-g — DÉPLACER une tâche vers une autre liste, par la spine étendue
  # (`recordings#move` + `destination_parent_id`). Intra-projet : re-parent +
  # position en append (règle T-f). Inter-projet : le bucket suit sur TOUTE la
  # descendance (sous-tâches, commentaires) — sinon elles resteraient visibles
  # aux membres de l'ancien projet.
  test "déplacer vers une liste du même projet : re-parent, append, retour à la source" do
    post todoset_todolists_path(@set), params: { todolist: { title: "Origine" } }
    origine = Recording.where(recordable_type: "Todolist").order(:created_at).last
    post todoset_todolists_path(@set), params: { todolist: { title: "Destination" } }
    destination = Recording.where(recordable_type: "Todolist").order(:created_at).last
    post todolist_todos_path(origine), params: { todo: { title: "Nomade" } }
    todo = Recording.where(recordable_type: "Todo").order(:created_at).last
    post todolist_todos_path(destination), params: { todo: { title: "Locale" } }

    patch move_recording_path(todo), params: { destination_parent_id: destination.id, retour: "todoset" }
    assert_redirected_to todoset_path(@set)

    todo.reload
    assert_equal destination.id, todo.parent_id
    assert_equal %w[Locale Nomade],
      destination.children.where(recordable_type: "Todo").active.order(:position, :created_at).map(&:title),
      "la déplacée atterrit au PIED de la destination"
    assert_equal 0, origine.children.where(recordable_type: "Todo").active.count
  end

  test "déplacer vers un AUTRE projet : le bucket suit la tâche et sa descendance" do
    autre = Project.create!(hub: @hub, name: "Rucher", kind: "circle", creator: @user)
    autre.project_memberships.create!(user: @user)
    set_ailleurs = autre.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    liste_ailleurs = Recording.compose!(bucket: autre, creator: @user, parent: set_ailleurs,
                                        recordable: Todolist.new, title: "Essaims")

    post todoset_todolists_path(@set), params: { todolist: { title: "Origine" } }
    origine = Recording.where(recordable_type: "Todolist").order(:created_at).last
    post todolist_todos_path(origine), params: { todo: { title: "Migrante", subtask_titles: [ "Bagage" ] } }
    todo = Recording.where(recordable_type: "Todo").find_by!(title: "Migrante")
    post todo_comments_path(todo), params: { comment: { body: "<div>Bon voyage.</div>" } }

    patch move_recording_path(todo), params: { destination_parent_id: liste_ailleurs.id, retour: "todoset" }
    assert_redirected_to todoset_path(@set)

    todo.reload
    assert_equal liste_ailleurs.id, todo.parent_id
    assert_equal autre.id, todo.bucket_id, "le recording change de projet"
    assert_equal [ autre.id ], todo.children.map(&:bucket_id).uniq,
      "sous-tâches ET commentaires suivent — sinon ils resteraient visibles à l'ancien projet"
  end

  test "la destination doit être une liste VISIBLE — pas celle d'un autre hub" do
    autre_hub = hubs(:catalunya)
    projet_ailleurs = Project.create!(hub: autre_hub, name: "Ailleurs", kind: "circle", creator: @user)
    set_ailleurs = projet_ailleurs.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    liste_ailleurs = Recording.compose!(bucket: projet_ailleurs, creator: @user, parent: set_ailleurs,
                                        recordable: Todolist.new, title: "Interdite")

    post todoset_todolists_path(@set), params: { todolist: { title: "Origine" } }
    origine = Recording.where(recordable_type: "Todolist").order(:created_at).last
    post todolist_todos_path(origine), params: { todo: { title: "Sédentaire" } }
    todo = Recording.where(recordable_type: "Todo").order(:created_at).last

    patch move_recording_path(todo), params: { destination_parent_id: liste_ailleurs.id, retour: "todoset" }
    assert_response :not_found
    assert_equal origine.id, todo.reload.parent_id, "rien n'a bougé"
  end

  # T-h — COPIER une tâche (spine étendue : `recordings#copy` +
  # `destination_parent_id`). La copie emporte titre, échéance, assignés,
  # notes, groupe et sous-tâches ; les commentaires seulement si la case le
  # demande — avec leurs AUTEURS d'origine (c'est une copie de la discussion,
  # pas une réécriture). L'original ne bouge pas.
  test "copier une tâche : tout suit sauf les commentaires, l'original reste" do
    @project.project_memberships.create!(user: users(:two))
    post todoset_todolists_path(@set), params: { todolist: { title: "Souche" } }
    liste_source = Recording.where(recordable_type: "Todolist").order(:created_at).last
    post todolist_todos_path(liste_source), params: { todo: {
      title: "Matrice", due_on: "2026-09-01", assignee_ids: [ users(:two).id ],
      notes: "<div>Recette complète.</div>", subtask_titles: [ "Étape un", "Étape deux" ] } }
    original = Recording.where(recordable_type: "Todo").find_by!(title: "Matrice")
    post todo_comments_path(original), params: { comment: { body: "<div>Discussion.</div>" } }

    post todoset_todolists_path(@set), params: { todolist: { title: "Greffe" } }
    destination = Recording.where(recordable_type: "Todolist").order(:created_at).last

    assert_difference -> { Todo.count }, 3 do # la copie + ses deux sous-tâches
      patch copy_recording_path(original), params: { destination_parent_id: destination.id, retour: "todoset" }
    end
    assert_redirected_to todoset_path(@set)

    copie = destination.children.where(recordable_type: "Todo").order(:created_at).last
    assert_equal "Matrice", copie.title
    assert_equal Date.new(2026, 9, 1), copie.recordable.due_on
    assert_equal [ users(:two).id ], copie.recordable.assignee_ids
    assert_match "Recette", copie.recordable.notes.to_plain_text
    assert_equal [ "Étape un", "Étape deux" ],
      copie.children.where(recordable_type: "Todo").order(:position).map(&:title)
    assert_equal 0, copie.comments.count, "sans la case, la discussion ne suit pas"
    assert_not copie.recordable.completed?, "une copie est une tâche NEUVE"

    original.reload
    assert_equal liste_source.id, original.parent_id, "l'original n'a pas bougé"
    assert_equal 1, original.comments.count
  end

  test "copier avec « inclure les commentaires » : la discussion suit, auteurs compris" do
    autre = users(:two)
    @project.project_memberships.create!(user: autre)
    post todoset_todolists_path(@set), params: { todolist: { title: "Souche" } }
    liste_source = Recording.where(recordable_type: "Todolist").order(:created_at).last
    post todolist_todos_path(liste_source), params: { todo: { title: "Bavarde" } }
    original = Recording.where(recordable_type: "Todo").find_by!(title: "Bavarde")
    Recording.compose!(bucket: @project, creator: autre, parent: original,
                       recordable: Comment.new(body: "<div>Mot d'un autre.</div>"))

    patch copy_recording_path(original), params: { destination_parent_id: liste_source.id,
                                                   include_comments: "1", retour: "todoset" }

    copie = liste_source.children.where(recordable_type: "Todo").order(:created_at).last
    assert_not_equal original.id, copie.id, "la liste courante est une destination légale"
    assert_equal 1, copie.comments.count
    assert_equal autre.id, copie.comments.first.creator_id,
      "la copie d'une discussion garde ses auteurs — la signer autrement serait la réécrire"
  end

  # T-e — la fin de vie d'une ligne passe par la SPINE (mêmes routes que le
  # menu ··· des pages d'item) ; `retour=todoset` ramène à la liste, pas au
  # projet — on écarte une tâche, on n'a pas fini de lire la liste.
  test "archiver depuis la ligne renvoie à la liste, la tâche sort de l'écran" do
    post todoset_todolists_path(@set), params: { todolist: { title: "Sprint" } }
    list = Recording.where(recordable_type: "Todolist").order(:created_at).last
    post todolist_todos_path(list), params: { todo: { title: "Tailler la haie" } }
    todo = Recording.where(recordable_type: "Todo").order(:created_at).last

    patch archive_recording_path(todo), params: { retour: "todoset" }
    assert_redirected_to todoset_path(@set)
    assert_equal "archived", todo.reload.status

    # La racine des Tâches mène à React : la page v1 se lit en `?ancienne=1`.
    get response.location, params: { ancienne: 1 }
    assert_select "a[href=?]", todo_path(todo), count: 0
  end

  test "mettre à la corbeille depuis la ligne : même retour, statut trashed" do
    post todoset_todolists_path(@set), params: { todolist: { title: "Sprint" } }
    list = Recording.where(recordable_type: "Todolist").order(:created_at).last
    post todolist_todos_path(list), params: { todo: { title: "Vider la gouttière" } }
    todo = Recording.where(recordable_type: "Todo").order(:created_at).last

    patch trash_recording_path(todo), params: { retour: "todoset", q: "gout", display: "list" }
    assert_redirected_to todoset_path(@set, q: "gout", display: "list")
    assert_equal "trashed", todo.reload.status
  end

  test "sans retour, archiver renvoie au projet comme avant" do
    post todoset_todolists_path(@set), params: { todolist: { title: "Sprint" } }
    list = Recording.where(recordable_type: "Todolist").order(:created_at).last
    post todolist_todos_path(list), params: { todo: { title: "Ranger l'atelier" } }
    todo = Recording.where(recordable_type: "Todo").order(:created_at).last

    patch archive_recording_path(todo)
    assert_redirected_to project_path(@project)
  end

  test "sans contexte, l'édition depuis la page tâche revient comme avant" do
    post todoset_todolists_path(@set), params: { todolist: { title: "Sprint" } }
    list = Recording.where(recordable_type: "Todolist").order(:created_at).last
    post todolist_todos_path(list), params: { todo: { title: "Pailler" } }
    todo = Recording.where(recordable_type: "Todo").order(:created_at).last

    patch todo_path(todo), params: { todo: { title: "Pailler les planches" } },
      headers: { "HTTP_REFERER" => todo_url(todo) }
    assert_redirected_to todo_path(todo)
    assert_equal "Pailler les planches", todo.reload.title
  end
end
